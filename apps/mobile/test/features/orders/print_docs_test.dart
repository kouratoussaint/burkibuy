import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:burkibuy/core/supabase/providers.dart';
import 'package:burkibuy/design_system/components/mm_toast.dart';
import 'package:burkibuy/features/orders/data/print_docs.dart';
import 'package:burkibuy/features/orders/presentation/admin/print_pages.dart';

class _Repo extends Mock implements PrintRepository {}

/// Forme de admin_print_orders (test pgTAP 69).
Map<String, dynamic> _json(String id, {int lines = 1, int balance = 6000, bool pickup = false}) => {
  'id': id,
  'number': 'BB-00000$id',
  'created_at': '2026-12-17T09:30:00Z',
  'status': 'approved',
  'customer': 'Awa Zongo',
  'phone': '+22670000001',
  'fulfillment': pickup ? 'pickup' : 'delivery',
  'city': 'Ouagadougou',
  'district': 'Patte d’Oie',
  'landmark': 'Derrière la pharmacie',
  'note': 'Appeler avant',
  'team_notes': ['Cliente fidèle'],
  'items': [
    for (var i = 0; i < lines; i++) {'product': 'T-shirt $i', 'color': 'Noir', 'size': 'M', 'quantity': 2},
  ],
  'total_fcfa': 9000,
  'paid_fcfa': 9000 - balance,
  'balance_fcfa': balance,
  'courier': 'Issa',
};

void main() {
  test('lecture, téléphone, lieu', () {
    final o = PrintOrder.fromJson(_json('1', lines: 2));
    expect(o.pieces, 4);
    expect(o.teamNotes, ['Cliente fidèle']);
    expect(o.place, 'Ouagadougou · Patte d’Oie');
    expect(PrintOrder.fromJson(_json('2', pickup: true)).place, 'Boutique BurkiBuy');
    expect(printPhone('+22670000001'), '+226 70 00 00 01');
    expect(printPhone('0700'), '0700');
  });

  test('mise en page : 2 bons par page (1 au-delà de 9 lignes), 4 étiquettes par page', () {
    final orders = [
      for (final (id, lines) in [('1', 1), ('2', 12), ('3', 3), ('4', 2), ('5', 1)])
        PrintOrder.fromJson(_json(id, lines: lines)),
    ];
    final l = printLayout(orders, PrintKind.both);
    expect([for (final p in l.slips) p.map((o) => o.id).join()], ['2', '13', '45']);
    expect([for (final p in l.labels) p.length], [4, 1]);
    expect(printLayout(orders, PrintKind.slips).labels, isEmpty);
    expect(printLayout(orders, PrintKind.labels).slips, isEmpty);
    expect(printFileName(PrintKind.labels, orders.take(1).toList()), 'burkibuy-etiquettes-BB-000001');
    expect(printFileName(PrintKind.both, orders), 'burkibuy-bons-etiquettes-5-commandes');
  });

  test('PDF fabriqué (bons et étiquettes)', () async {
    final pdf = await buildPrintPdf([
      PrintOrder.fromJson(_json('1')),
      PrintOrder.fromJson(_json('2', lines: 11, balance: 0)),
    ], PrintKind.both);
    expect(String.fromCharCodes(pdf.take(4)), '%PDF');
  });

  group('aperçu', () {
    late _Repo repo;
    final printed = <String>[];
    final shared = <String>[];
    setUp(() {
      repo = _Repo();
      printed.clear();
      shared.clear();
      when(() => repo.toPrepare()).thenAnswer((_) async => ['1', '2']);
      when(() => repo.orders(any(), teamNotes: any(named: 'teamNotes'))).thenAnswer(
        (i) async => [for (final id in i.positionalArguments.first as List<String>) PrintOrder.fromJson(_json(id))],
      );
      when(() => repo.markPreparing(any())).thenAnswer((_) async => 2);
    });
    tearDown(MmToast.hide);

    Future<void> pump(WidgetTester tester, {List<String>? ids, Set<String> perms = const {'orders.read'}}) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            printRepositoryProvider.overrideWithValue(repo),
            myPermissionsProvider.overrideWith((ref) async => perms),
            printActionsProvider.overrideWithValue((
              print: (Uint8List b, String n) async => printed.add(n),
              share: (Uint8List b, String n) async => shared.add(n),
              pages: (Uint8List b) => const Stream<Uint8List>.empty(),
            )),
          ],
          child: MaterialApp(
            home: AdminPrintPage(ids: ids, kind: PrintKind.both),
          ),
        ),
      );
      await tester.runAsync(() => Future<void>.delayed(const Duration(seconds: 2)));
      await tester.pumpAndSettle();
    }

    testWidgets('toutes les commandes à préparer : imprimer et passer « En préparation »', (tester) async {
      await pump(tester, perms: const {'orders.read', 'orders.manage'});
      expect(find.text('2 commandes · 2 pages A4'), findsOneWidget);
      verify(() => repo.orders(['1', '2'], teamNotes: true)).called(1);
      await tester.tap(find.byKey(const ValueKey('print-prepare')));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('print-print')));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
      await tester.pumpAndSettle();
      expect(printed, ['burkibuy-bons-etiquettes-2-commandes']);
      verify(() => repo.markPreparing(['1', '2'])).called(1);
      expect(find.textContaining('passées à « En préparation »'), findsOneWidget);
    });

    testWidgets('une commande : partager, sans option de passage sans orders.manage, notes retirées', (tester) async {
      await pump(tester, ids: ['7']);
      expect(find.byKey(const ValueKey('print-prepare')), findsNothing);
      await tester.tap(find.byKey(const ValueKey('print-notes')));
      await tester.runAsync(() => Future<void>.delayed(const Duration(seconds: 2)));
      await tester.pumpAndSettle();
      verify(() => repo.orders(['7'], teamNotes: false)).called(1);
      await tester.tap(find.byKey(const ValueKey('print-share')));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
      await tester.pumpAndSettle();
      expect(shared, ['burkibuy-bons-etiquettes-BB-000007']);
      verifyNever(() => repo.markPreparing(any()));
    });
  });
}
