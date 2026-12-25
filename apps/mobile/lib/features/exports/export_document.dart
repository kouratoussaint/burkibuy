import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:share_plus/share_plus.dart';

/// Exports Excel (.xlsx) et PDF de la console Android (16/12/2026, D65), partagés par la feuille de partage du
/// téléphone (WhatsApp, e-mail, Drive, Fichiers…). Montants en nombres dans Excel, « 9 000 F » dans le PDF.
class ExportColumn<T> {
  const ExportColumn(this.header, this.value, {this.money = false, this.width = 14});

  final String header;
  final Object? Function(T row) value;

  /// Montant en FCFA : nombre au format « 9 000 » dans Excel, « 9 000 F » dans le PDF, aligné à droite.
  final bool money;

  /// Largeur Excel, en caractères.
  final double width;
}

class ExportSpec<T> {
  const ExportSpec({
    required this.title,
    required this.filename,
    required this.columns,
    required this.rows,
    this.subtitle,
    this.totals = false,
  });

  final String title;
  final String? subtitle;

  /// Nom du fichier sans extension (« burkibuy-commandes-2026-12-16 »).
  final String filename;
  final List<ExportColumn<T>> columns;
  final List<T> rows;

  /// Ligne de total : somme des colonnes de montants.
  final bool totals;

  /// Cellules (nombres ou textes), ligne de total comprise.
  List<List<Object?>> data() {
    final body = [
      for (final r in rows) [for (final c in columns) c.value(r)],
    ];
    if (totals && rows.isNotEmpty) {
      body.add([
        for (var i = 0; i < columns.length; i++)
          columns[i].money
              ? body.fold<num>(0, (a, row) => a + (row[i] is num ? row[i]! as num : 0))
              : (i == 0 ? 'Total' : null),
      ]);
    }
    return body;
  }
}

String exportName(String what, [DateTime? now]) {
  final d = now ?? DateTime.now();
  String two(int n) => n.toString().padLeft(2, '0');
  return 'burkibuy-$what-${d.year}-${two(d.month)}-${two(d.day)}';
}

/// « 9 000 F » (espaces simples).
String pdfMoney(num n) {
  final s = n.round().abs().toString();
  final b = StringBuffer();
  for (var i = 0; i < s.length; i++) {
    if (i > 0 && (s.length - i) % 3 == 0) b.write(' ');
    b.write(s[i]);
  }
  return '${n < 0 ? '-' : ''}$b F';
}

// ------------------------------------------------------------------------------------------------ Excel
String _col(int i) {
  var n = i + 1;
  var s = '';
  while (n > 0) {
    final m = (n - 1) % 26;
    s = String.fromCharCode(65 + m) + s;
    n = (n - m - 1) ~/ 26;
  }
  return s;
}

String _xml(String s) =>
    const HtmlEscape(HtmlEscapeMode.element)
        .convert(s)
        .replaceAll(RegExp('[\u0000-\u0008\u000B\u000C\u000E-\u001F]'), '');

/// Feuille XML d'un export : en-tête orange figé, montants au format « # ##0 », ligne de total en gras.
String _sheetXml<T>(ExportSpec<T> spec) {
  final data = spec.data();
  final last = spec.totals && spec.rows.isNotEmpty ? data.length - 1 : -1;
  final rows = StringBuffer();
  String cell(int r, int c, Object? v, {required bool bold, required bool header}) {
    final ref = '${_col(c)}${r + 1}';
    if (v == null) return '';
    final money = spec.columns[c].money;
    if (v is num && !header) {
      final style = money ? (bold ? 4 : 2) : (bold ? 3 : 0);
      return '<c r="$ref" s="$style"><v>$v</v></c>';
    }
    final style = header ? 1 : (bold ? 3 : 0);
    return '<c r="$ref" t="inlineStr" s="$style"><is><t xml:space="preserve">${_xml(v.toString())}</t></is></c>';
  }

  rows.write('<row r="1">');
  for (var c = 0; c < spec.columns.length; c++) {
    rows.write(cell(0, c, spec.columns[c].header, bold: true, header: true));
  }
  rows.write('</row>');
  for (var r = 0; r < data.length; r++) {
    rows.write('<row r="${r + 2}">');
    for (var c = 0; c < spec.columns.length; c++) {
      rows.write(cell(r + 1, c, data[r][c], bold: r == last, header: false));
    }
    rows.write('</row>');
  }
  final cols = [
    for (var c = 0; c < spec.columns.length; c++)
      '<col min="${c + 1}" max="${c + 1}" width="${spec.columns[c].width}" customWidth="1"/>',
  ].join();
  return '$_head<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">'
      '<sheetViews><sheetView workbookViewId="0"><pane ySplit="1" topLeftCell="A2" activePane="bottomLeft" state="frozen"/></sheetView></sheetViews>'
      '<cols>$cols</cols><sheetData>$rows</sheetData></worksheet>';
}

const _head = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n';

/// Nom d'onglet Excel : 31 caractères au plus, sans \ / ? * [ ] :, unique dans le classeur.
String _sheetName(String title, Set<String> used) {
  var name = title.replaceAll(RegExp(r'[\\/?*\[\]:]'), ' ');
  if (name.length > 31) name = name.substring(0, 31);
  var unique = name;
  for (var i = 2; used.contains(unique); i++) {
    final suffix = ' ($i)';
    unique = (name.length + suffix.length > 31 ? name.substring(0, 31 - suffix.length) : name) + suffix;
  }
  used.add(unique);
  return unique;
}

/// Classeur .xlsx minimal (une feuille, en-tête orange figé, montants au format « # ##0 »), sans dépendance lourde.
Uint8List buildXlsx<T>(ExportSpec<T> spec) => buildWorkbook([spec]);

/// Classeur à plusieurs onglets (un par partie, statistiques v6). Les feuilles vides sont omises.
Uint8List buildWorkbook(List<ExportSpec<dynamic>> specs) {
  final sheets = [
    for (final s in specs)
      if (s.rows.isNotEmpty || specs.length == 1) s,
  ];
  if (sheets.isEmpty) throw StateError('Aucune donnée à exporter sur cette période.');
  final used = <String>{};
  final names = [for (final s in sheets) _xml(_sheetName(s.title, used))];
  final n = sheets.length;
  final files = <String, String>{
    '[Content_Types].xml':
        '$_head<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
        '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>'
        '<Default Extension="xml" ContentType="application/xml"/>'
        '<Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>'
        '${[for (var i = 1; i <= n; i++) '<Override PartName="/xl/worksheets/sheet$i.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>'].join()}'
        '<Override PartName="/xl/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml"/>'
        '</Types>',
    '_rels/.rels':
        '$_head<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
        '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/>'
        '</Relationships>',
    'xl/workbook.xml':
        '$_head<workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" '
        'xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">'
        '<sheets>${[for (var i = 1; i <= n; i++) '<sheet name="${names[i - 1]}" sheetId="$i" r:id="rId$i"/>'].join()}</sheets></workbook>',
    'xl/_rels/workbook.xml.rels':
        '$_head<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
        '${[for (var i = 1; i <= n; i++) '<Relationship Id="rId$i" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet$i.xml"/>'].join()}'
        '<Relationship Id="rId${n + 1}" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/>'
        '</Relationships>',
    'xl/styles.xml':
        '$_head<styleSheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">'
        '<numFmts count="1"><numFmt numFmtId="164" formatCode="#,##0"/></numFmts>'
        '<fonts count="3"><font><sz val="11"/><name val="Calibri"/></font><font><b/><sz val="11"/><name val="Calibri"/></font><font><b/><sz val="11"/><color rgb="FFFFFFFF"/><name val="Calibri"/></font></fonts>'
        '<fills count="3"><fill><patternFill patternType="none"/></fill><fill><patternFill patternType="gray125"/></fill>'
        '<fill><patternFill patternType="solid"><fgColor rgb="FF306E35"/><bgColor indexed="64"/></patternFill></fill></fills>'
        '<borders count="1"><border><left/><right/><top/><bottom/><diagonal/></border></borders>'
        '<cellStyleXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0"/></cellStyleXfs>'
        '<cellXfs count="5">'
        '<xf numFmtId="0" fontId="0" fillId="0" borderId="0" xfId="0"/>'
        '<xf numFmtId="0" fontId="2" fillId="2" borderId="0" xfId="0" applyFont="1" applyFill="1"/>'
        '<xf numFmtId="164" fontId="0" fillId="0" borderId="0" xfId="0" applyNumberFormat="1"/>'
        '<xf numFmtId="0" fontId="1" fillId="0" borderId="0" xfId="0" applyFont="1"/>'
        '<xf numFmtId="164" fontId="1" fillId="0" borderId="0" xfId="0" applyFont="1" applyNumberFormat="1"/>'
        '</cellXfs></styleSheet>',
    for (var i = 1; i <= n; i++) 'xl/worksheets/sheet$i.xml': _sheetXml(sheets[i - 1]),
  };
  final archive = Archive();
  files.forEach((name, content) {
    final bytes = utf8.encode(content);
    archive.addFile(ArchiveFile(name, bytes.length, bytes));
  });
  return Uint8List.fromList(ZipEncoder().encode(archive));
}

// ------------------------------------------------------------------------------------------------ PDF
const pdfOrange = PdfColor.fromInt(0xFF306E35);
const pdfInk = PdfColor.fromInt(0xFF111827);
const pdfMuted = PdfColor.fromInt(0xFF4B5563);
const pdfLine = PdfColor.fromInt(0xFFE5E7EB);

/// Polices de l'application (Inter pour le texte, Poppins pour les titres) et logo officiel, lus une fois.
class PdfKit {
  PdfKit._(this.regular, this.semi, this.title, this.logo, this.receiptLogo);

  final pw.Font regular;
  final pw.Font semi;
  final pw.Font title;
  final pw.MemoryImage logo;

  /// Reçus : logo officiel version fond blanc (choix du 16/12/2026, D67), fichier reçu tel quel.
  final pw.MemoryImage receiptLogo;

  static PdfKit? _cache;
  static Future<PdfKit> load() async {
    if (_cache != null) return _cache!;
    final regular = await rootBundle.load('assets/fonts/Inter-Regular.ttf');
    final semi = await rootBundle.load('assets/fonts/Inter-SemiBold.ttf');
    final title = await rootBundle.load('assets/fonts/Poppins-Bold.ttf');
    final logo = await rootBundle.load('assets/brand/logo.png');
    final receiptLogo = await rootBundle.load('assets/brand/logo-fond-blanc.png');
    return _cache = PdfKit._(
      pw.Font.ttf(regular),
      pw.Font.ttf(semi),
      pw.Font.ttf(title),
      pw.MemoryImage(logo.buffer.asUint8List(logo.offsetInBytes, logo.lengthInBytes)),
      pw.MemoryImage(receiptLogo.buffer.asUint8List(receiptLogo.offsetInBytes, receiptLogo.lengthInBytes)),
    );
  }

  pw.ThemeData get theme => pw.ThemeData.withFont(base: regular, bold: semi);
}

String pdfStamp(DateTime d) {
  String two(int n) => n.toString().padLeft(2, '0');
  return '${two(d.day)}/${two(d.month)}/${d.year} ${two(d.hour)}:${two(d.minute)}';
}

/// Liste en PDF A4 (paysage au-delà de 6 colonnes) : logo, titre, en-tête orange, numéros de page.
Future<Uint8List> buildTablePdf<T>(ExportSpec<T> spec, {DateTime? now}) async {
  final kit = await PdfKit.load();
  final data = spec.data();
  final last = spec.totals && spec.rows.isNotEmpty ? data.length - 1 : -1;
  final edited = 'Édité le ${pdfStamp(now ?? DateTime.now())}';
  final doc = pw.Document(theme: kit.theme, title: spec.title, author: 'BurkiBuy');
  doc.addPage(
    pw.MultiPage(
      pageFormat: spec.columns.length > 6 ? PdfPageFormat.a4.landscape : PdfPageFormat.a4,
      margin: const pw.EdgeInsets.fromLTRB(36, 30, 36, 36),
      header: (ctx) => pw.Padding(
        padding: const pw.EdgeInsets.only(bottom: 12),
        child: pw.Row(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Image(kit.logo, height: 34),
            pw.Spacer(),
            pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.end,
              children: [
                pw.Text(
                  spec.title,
                  style: pw.TextStyle(font: kit.title, fontSize: 16, color: pdfInk),
                ),
                pw.Text(
                  [if (spec.subtitle != null && spec.subtitle!.isNotEmpty) spec.subtitle!, edited].join(' · '),
                  style: const pw.TextStyle(fontSize: 8.5, color: pdfMuted),
                ),
              ],
            ),
          ],
        ),
      ),
      footer: (ctx) => pw.Row(
        children: [
          pw.Text('BurkiBuy · ${spec.title}', style: const pw.TextStyle(fontSize: 8, color: pdfMuted)),
          pw.Spacer(),
          pw.Text(
            'Page ${ctx.pageNumber} / ${ctx.pagesCount}',
            style: const pw.TextStyle(fontSize: 8, color: pdfMuted),
          ),
        ],
      ),
      build: (ctx) => [
        pw.TableHelper.fromTextArray(
          headers: [for (final c in spec.columns) c.header],
          data: [
            for (final row in data)
              [
                for (var i = 0; i < row.length; i++)
                  row[i] == null
                      ? ''
                      : (spec.columns[i].money && row[i] is num ? pdfMoney(row[i]! as num) : row[i].toString()),
              ],
          ],
          headerStyle: pw.TextStyle(font: kit.semi, fontSize: 8.5, color: PdfColors.white),
          headerDecoration: const pw.BoxDecoration(color: pdfOrange),
          cellStyle: const pw.TextStyle(fontSize: 8.5, color: pdfInk),
          cellAlignments: {
            for (var i = 0; i < spec.columns.length; i++)
              i: spec.columns[i].money ? pw.Alignment.centerRight : pw.Alignment.centerLeft,
          },
          oddRowDecoration: const pw.BoxDecoration(color: PdfColor.fromInt(0xFFF9FAFB)),
          border: const pw.TableBorder(horizontalInside: pw.BorderSide(color: pdfLine, width: .5)),
          cellPadding: const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 3),
          textStyleBuilder: (index, rowData, rowNum) =>
              rowNum - 1 == last ? pw.TextStyle(font: kit.semi, fontSize: 8.5) : null,
        ),
      ],
    ),
  );
  return doc.save();
}

// ------------------------------------------------------------------------------------------------ Partage
/// Écrit le fichier dans le dossier temporaire et ouvre la feuille de partage du téléphone.
Future<void> shareBytes(Uint8List bytes, String name, String mime, {String? subject}) async {
  final dir = await getTemporaryDirectory();
  final file = File('${dir.path}/$name');
  await file.writeAsBytes(bytes, flush: true);
  await SharePlus.instance.share(
    ShareParams(
      files: [XFile(file.path, mimeType: mime, name: name)],
      subject: subject ?? name,
    ),
  );
}

const xlsxMime = 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet';
const pdfMime = 'application/pdf';
