import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/supabase/providers.dart';
import '../../catalog/data/catalog_repository.dart';
import '../../exports/export_document.dart';
import 'admin_orders_repository.dart' show staffStatusLabel;

/// Lot P2-C (D103) : bons de préparation (2 par page A4, à découper) et étiquettes de livraison (4 par page A4,
/// format A6), en PDF pour une imprimante de bureau. Mêmes règles que la console Web (printDocs.ts).
enum PrintKind {
  slips('Bon de préparation', 'bons'),
  labels('Étiquette de livraison', 'etiquettes'),
  both('Les deux', 'bons-etiquettes');

  const PrintKind(this.label, this.file);
  final String label;
  final String file;
}

typedef PrintItem = ({String product, String? color, String? size, int quantity});

class PrintOrder {
  const PrintOrder({
    required this.id,
    required this.number,
    required this.createdAt,
    required this.status,
    required this.customer,
    required this.pickup,
    required this.items,
    required this.total,
    required this.paid,
    required this.balance,
    this.due = 0,
    this.courierFee = 0,
    this.phone,
    this.city,
    this.district,
    this.landmark,
    this.note,
    this.teamNotes = const [],
    this.courier,
  });

  factory PrintOrder.fromJson(Map<String, dynamic> j) {
    int n(Object? v) => (v as num? ?? 0).toInt();
    return PrintOrder(
      id: j['id'] as String,
      number: j['number'] as String,
      createdAt: DateTime.parse(j['created_at'] as String).toLocal(),
      status: j['status'] as String,
      customer: j['customer'] as String? ?? 'Client sans nom',
      phone: j['phone'] as String?,
      pickup: j['fulfillment'] == 'pickup',
      city: j['city'] as String?,
      district: j['district'] as String?,
      landmark: j['landmark'] as String?,
      note: j['note'] as String?,
      teamNotes: [for (final x in (j['team_notes'] as List? ?? const [])) x as String],
      items: [
        for (final i in (j['items'] as List? ?? const []).cast<Map<String, dynamic>>())
          (
            product: i['product'] as String,
            color: i['color'] as String?,
            size: i['size'] as String?,
            quantity: n(i['quantity']),
          ),
      ],
      total: n(j['total_fcfa']),
      paid: n(j['paid_fcfa']),
      balance: n(j['balance_fcfa']),
      due: n(j['due_fcfa'] ?? j['total_fcfa']),
      courierFee: j['delivery_apart'] == true ? n(j['delivery_fee_fcfa']) : 0,
      courier: j['courier'] as String?,
    );
  }

  final String id;
  final String number;
  final DateTime createdAt;
  final String status;
  final String customer;
  final String? phone;
  final bool pickup;
  final String? city;
  final String? district;
  final String? landmark;
  final String? note;
  final List<String> teamNotes;
  final List<PrintItem> items;
  final int total;
  final int paid;
  final int balance;

  /// Dû sans la livraison, et livraison remise au livreur en espèces.
  final int due;
  final int courierFee;
  final String? courier;

  int get pieces => items.fold(0, (a, i) => a + i.quantity);
  String get place => pickup
      ? 'Boutique BurkiBuy'
      : [city, district].whereType<String>().where((x) => x.isNotEmpty).join(' · ').ifEmpty('Adresse à préciser');
}

extension on String {
  String ifEmpty(String other) => isEmpty ? other : this;
}

/// « +22670000001 » → « +226 70 00 00 01 » ; autre format laissé tel quel.
String printPhone(String? p) {
  final m = RegExp(r'^\+226(\d{2})(\d{2})(\d{2})(\d{2})$').firstMatch(p ?? '');
  return m == null ? (p ?? '') : '+226 ${m[1]} ${m[2]} ${m[3]} ${m[4]}';
}

/// Nombre de lignes d'articles au-delà duquel un bon prend une page entière.
const slipMaxRows = 9;

/// Répartition sur les pages A4 : deux bons par page (un seul si la commande a beaucoup d'articles), quatre étiquettes.
({List<List<PrintOrder>> slips, List<List<PrintOrder>> labels}) printLayout(List<PrintOrder> orders, PrintKind kind) {
  final slips = <List<PrintOrder>>[];
  if (kind != PrintKind.labels) {
    PrintOrder? pending;
    for (final o in orders) {
      if (o.items.length > slipMaxRows) {
        slips.add([o]);
      } else if (pending != null) {
        slips.add([pending, o]);
        pending = null;
      } else {
        pending = o;
      }
    }
    if (pending != null) slips.add([pending]);
  }
  final labels = <List<PrintOrder>>[];
  if (kind != PrintKind.slips) {
    for (var i = 0; i < orders.length; i += 4) {
      labels.add(orders.sublist(i, i + 4 > orders.length ? orders.length : i + 4));
    }
  }
  return (slips: slips, labels: labels);
}

String _money(int n) {
  final s = n.toString();
  final b = StringBuffer();
  for (var i = 0; i < s.length; i++) {
    if (i > 0 && (s.length - i) % 3 == 0) b.write(' ');
    b.write(s[i]);
  }
  return '$b F';
}

String _dateTime(DateTime d) {
  String two(int v) => v.toString().padLeft(2, '0');
  return '${two(d.day)}/${two(d.month)}/${d.year} ${two(d.hour)}:${two(d.minute)}';
}

const _ink = PdfColor.fromInt(0xFF111827);
const _muted = PdfColor.fromInt(0xFF4B5563);
const _line = PdfColor.fromInt(0xFFD1D5DB);
const _cut = PdfColor.fromInt(0xFF9CA3AF);

pw.Widget _slip(PdfKit kit, PrintOrder o) {
  const small = pw.TextStyle(fontSize: 8, color: _muted);
  pw.Widget cell(String t, {bool bold = false, bool center = false, double size = 9}) => pw.Padding(
    padding: const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 3),
    child: pw.Text(
      t,
      textAlign: center ? pw.TextAlign.center : pw.TextAlign.left,
      style: pw.TextStyle(fontSize: size, font: bold ? kit.semi : kit.regular, color: _ink),
    ),
  );
  pw.Widget note(String text, {bool dashed = false}) => pw.Container(
    width: double.infinity,
    margin: const pw.EdgeInsets.only(top: 5),
    padding: const pw.EdgeInsets.all(5),
    decoration: pw.BoxDecoration(
      border: pw.Border.all(
        color: dashed ? _ink : _line,
        width: .6,
        style: dashed ? pw.BorderStyle.dashed : pw.BorderStyle.solid,
      ),
      borderRadius: pw.BorderRadius.circular(3),
    ),
    child: pw.Text(text, style: const pw.TextStyle(fontSize: 8.5)),
  );
  return pw.Column(
    crossAxisAlignment: pw.CrossAxisAlignment.start,
    children: [
      pw.Row(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Image(kit.receiptLogo, height: 26),
          pw.SizedBox(width: 10),
          pw.Expanded(
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                pw.Text(
                  'BON DE PRÉPARATION',
                  style: pw.TextStyle(font: kit.semi, fontSize: 7.5, color: _muted),
                ),
                pw.Text(o.number, style: pw.TextStyle(font: kit.title, fontSize: 18)),
              ],
            ),
          ),
          pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.end,
            children: [
              pw.Text('Commande du ${_dateTime(o.createdAt)}', style: small),
              pw.Text('Étape : ${staffStatusLabel(o.status)}', style: small),
            ],
          ),
        ],
      ),
      pw.Divider(color: _ink, thickness: 1.2, height: 10),
      pw.Row(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Expanded(
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                pw.Text(
                  'CLIENT',
                  style: pw.TextStyle(font: kit.semi, fontSize: 7, color: _muted),
                ),
                pw.Text(o.customer, style: pw.TextStyle(font: kit.semi, fontSize: 9.5)),
                pw.Text(printPhone(o.phone), style: const pw.TextStyle(fontSize: 9)),
              ],
            ),
          ),
          pw.Expanded(
            flex: 3,
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                pw.Text(
                  'REMISE',
                  style: pw.TextStyle(font: kit.semi, fontSize: 7, color: _muted),
                ),
                pw.Text(
                  '${o.pickup ? 'Retrait' : 'Livraison'} · ${o.place}',
                  style: pw.TextStyle(font: kit.semi, fontSize: 9.5),
                ),
                if (!o.pickup && (o.landmark ?? '').isNotEmpty)
                  pw.Text(o.landmark!, style: const pw.TextStyle(fontSize: 9, color: _muted)),
              ],
            ),
          ),
        ],
      ),
      pw.SizedBox(height: 6),
      pw.Table(
        columnWidths: const {
          0: pw.FlexColumnWidth(4),
          1: pw.FlexColumnWidth(2),
          2: pw.FixedColumnWidth(44),
          3: pw.FixedColumnWidth(34),
          4: pw.FixedColumnWidth(34),
        },
        border: const pw.TableBorder(horizontalInside: pw.BorderSide(color: _line, width: .5)),
        children: [
          pw.TableRow(
            decoration: const pw.BoxDecoration(color: PdfColor.fromInt(0xFFF3F4F6)),
            children: [
              for (final (h, c) in [
                ('Article', false),
                ('Couleur', false),
                ('Taille', true),
                ('Qté', true),
                ('Prêt', true),
              ])
                cell(h, bold: true, center: c, size: 7.5),
            ],
          ),
          for (final i in o.items)
            pw.TableRow(
              verticalAlignment: pw.TableCellVerticalAlignment.middle,
              children: [
                cell(i.product, size: o.items.length > 6 ? 8 : 9),
                cell(i.color ?? '—', size: o.items.length > 6 ? 8 : 9),
                cell(i.size ?? '—', bold: true, center: true),
                cell('${i.quantity}', bold: true, center: true, size: 10),
                pw.Center(
                  child: pw.Container(
                    width: 10,
                    height: 10,
                    decoration: pw.BoxDecoration(border: pw.Border.all(color: _ink, width: .8)),
                  ),
                ),
              ],
            ),
        ],
      ),
      pw.SizedBox(height: 4),
      pw.Row(
        children: [
          pw.Text('${o.pieces} pièce${o.pieces > 1 ? 's' : ''}', style: pw.TextStyle(font: kit.semi, fontSize: 8.5)),
          pw.Spacer(),
          pw.Text(
            'Total ${_money(o.total)} · payé ${_money(o.paid)} · reste à encaisser ${_money(o.balance)}${o.courierFee > 0 ? ' · livreur ${_money(o.courierFee)}' : ''}',
            style: const pw.TextStyle(fontSize: 8.5),
          ),
        ],
      ),
      if ((o.note ?? '').isNotEmpty) note('Note du client : ${o.note}'),
      if (o.teamNotes.isNotEmpty) note('Note de l’équipe : ${o.teamNotes.join(' · ')}', dashed: true),
      pw.Spacer(),
      pw.Row(
        children: [
          pw.Expanded(child: pw.Text('Préparé par : ______________________', style: const pw.TextStyle(fontSize: 8.5))),
          pw.Expanded(child: pw.Text('Vérifié par : ______________________', style: const pw.TextStyle(fontSize: 8.5))),
        ],
      ),
    ],
  );
}

pw.Widget _label(PdfKit kit, PrintOrder o) {
  final paid = o.balance == 0;
  return pw.Container(
    margin: const pw.EdgeInsets.all(11),
    padding: const pw.EdgeInsets.all(14),
    decoration: pw.BoxDecoration(border: pw.Border.all(color: const PdfColor.fromInt(0xFFE5E7EB), width: .6)),
    child: pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        pw.Row(
          children: [
            pw.Image(kit.receiptLogo, height: 16),
            pw.SizedBox(width: 6),
            pw.Text(
              '${_dateTime(o.createdAt).substring(0, 10)} · ${o.pieces} article${o.pieces > 1 ? 's' : ''}',
              style: const pw.TextStyle(fontSize: 7.5, color: _muted),
            ),
          ],
        ),
        pw.SizedBox(height: 6),
        pw.Text(o.number, style: pw.TextStyle(font: kit.title, fontSize: 26)),
        pw.Text(
          o.pickup ? 'RETRAIT EN BOUTIQUE' : 'LIVRAISON',
          style: pw.TextStyle(font: kit.semi, fontSize: 7.5, color: _muted, letterSpacing: .8),
        ),
        pw.SizedBox(height: 4),
        pw.Text(o.customer, style: pw.TextStyle(font: kit.title, fontSize: 15)),
        pw.Text(printPhone(o.phone), style: pw.TextStyle(font: kit.semi, fontSize: 12)),
        pw.SizedBox(height: 4),
        pw.Text(o.place, style: pw.TextStyle(font: kit.semi, fontSize: 10.5)),
        if (!o.pickup && (o.landmark ?? '').isNotEmpty)
          pw.Text(o.landmark!, maxLines: 3, style: const pw.TextStyle(fontSize: 9, color: _muted)),
        pw.Spacer(),
        pw.Row(
          crossAxisAlignment: pw.CrossAxisAlignment.end,
          children: [
            pw.Expanded(
              child: pw.Container(
                padding: const pw.EdgeInsets.fromLTRB(8, 6, 8, 6),
                decoration: pw.BoxDecoration(
                  color: paid ? null : _ink,
                  border: pw.Border.all(color: _ink, width: 1.4),
                  borderRadius: pw.BorderRadius.circular(3),
                ),
                child: pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    pw.Text(
                      paid ? 'PAYÉ' : 'À ENCAISSER',
                      style: pw.TextStyle(font: kit.semi, fontSize: 7, color: paid ? _ink : PdfColors.white),
                    ),
                    pw.Text(
                      _money(paid ? (o.due == 0 ? o.total : o.due) : o.balance),
                      style: pw.TextStyle(font: kit.title, fontSize: 17, color: paid ? _ink : PdfColors.white),
                    ),
                  ],
                ),
              ),
            ),
            pw.SizedBox(width: 8),
            pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.end,
              children: [
                if (o.courierFee > 0)
                  pw.Text('Livraison ${_money(o.courierFee)}', style: pw.TextStyle(font: kit.semi, fontSize: 9)),
                if (!o.pickup) pw.Text('Livreur', style: const pw.TextStyle(fontSize: 7.5, color: _muted)),
                pw.Text(o.courier ?? '—', style: pw.TextStyle(font: kit.semi, fontSize: 9)),
              ],
            ),
          ],
        ),
      ],
    ),
  );
}

/// Construit le PDF des bons et/ou étiquettes (pages A4).
Future<Uint8List> buildPrintPdf(List<PrintOrder> orders, PrintKind kind) async {
  final kit = await PdfKit.load();
  final doc = pw.Document(theme: kit.theme, title: 'BurkiBuy · ${kind.label}');
  final l = printLayout(orders, kind);
  const a4 = PdfPageFormat.a4;
  for (final page in l.slips) {
    doc.addPage(
      pw.Page(
        pageFormat: a4,
        margin: pw.EdgeInsets.zero,
        build: (_) => page.length == 1 && page.first.items.length > slipMaxRows
            ? pw.Padding(padding: const pw.EdgeInsets.all(30), child: _slip(kit, page.first))
            : pw.Column(
                children: [
                  pw.SizedBox(
                    height: a4.height / 2,
                    child: pw.Padding(
                      padding: const pw.EdgeInsets.fromLTRB(34, 28, 34, 22),
                      child: _slip(kit, page.first),
                    ),
                  ),
                  pw.Container(height: .8, color: _cut),
                  if (page.length > 1)
                    pw.Expanded(
                      child: pw.Padding(
                        padding: const pw.EdgeInsets.fromLTRB(34, 26, 34, 22),
                        child: _slip(kit, page[1]),
                      ),
                    ),
                ],
              ),
      ),
    );
  }
  for (final page in l.labels) {
    doc.addPage(
      pw.Page(
        pageFormat: a4,
        margin: pw.EdgeInsets.zero,
        build: (_) {
          pw.Widget cell(int i) => pw.SizedBox(
            width: a4.width / 2,
            height: a4.height / 2,
            child: i < page.length ? _label(kit, page[i]) : null,
          );
          return pw.Stack(
            children: [
              pw.Column(
                children: [
                  pw.Row(children: [cell(0), cell(1)]),
                  pw.Row(children: [cell(2), cell(3)]),
                ],
              ),
              pw.Positioned(
                left: a4.width / 2,
                top: 0,
                child: pw.Container(width: .8, height: a4.height, color: _cut),
              ),
              pw.Positioned(
                left: 0,
                top: a4.height / 2,
                child: pw.Container(width: a4.width, height: .8, color: _cut),
              ),
            ],
          );
        },
      ),
    );
  }
  return doc.save();
}

String printFileName(PrintKind kind, List<PrintOrder> orders) =>
    'burkibuy-${kind.file}-${orders.length == 1 ? orders.first.number : '${orders.length}-commandes'}';

class PrintRepository {
  PrintRepository(this._client);

  final SupabaseClient _client;

  Future<T> _guard<T>(Future<T> Function() op) async {
    try {
      return await op();
    } on PostgrestException catch (e) {
      if (const {'22023', '42501'}.contains(e.code)) throw CatalogFailure(e.message);
      throw mapCatalogError(e);
    } catch (e) {
      if (e is CatalogFailure) rethrow;
      throw mapCatalogError(e);
    }
  }

  Future<List<PrintOrder>> orders(List<String> ids, {bool teamNotes = true}) => _guard(() async {
    final rows = await _client.rpc<List<dynamic>>(
      'admin_print_orders',
      params: {'p_ids': ids, 'p_team_notes': teamNotes},
    );
    return [for (final r in rows.cast<Map<String, dynamic>>()) PrintOrder.fromJson(r)];
  });

  Future<List<String>> toPrepare() => _guard(() async {
    final rows = await _client.rpc<List<dynamic>?>('admin_orders_to_prepare');
    return [for (final r in rows ?? const []) r as String];
  });

  Future<int> markPreparing(List<String> ids) =>
      _guard(() async => ((await _client.rpc<num>('admin_mark_preparing', params: {'p_ids': ids})).toInt()));
}

final printRepositoryProvider = Provider<PrintRepository>((ref) => PrintRepository(ref.watch(supabaseClientProvider)));
