import 'package:burkibuy/features/shops/admin/shop_sheet.dart';
import 'package:burkibuy/features/shops/statement.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

Map<String, dynamic> _statement({int balance = 12675, int returns = 0}) => {
  'month': '2026-11-01',
  'to': '2026-11-30',
  'issued_on': '2026-12-01',
  'complete': true,
  'shop': {'name': 'Awa Mode', 'city': 'Ouagadougou', 'district': 'Gounghin', 'owner': 'Ouédraogo Awa', 'phone': null},
  'totals': {
    'orders': 11,
    'sales_fcfa': 86500,
    'delivery_fcfa': 6000,
    'commission_fcfa': 4325,
    'cash_fcfa': 18000,
    'returns_fcfa': returns,
    'payouts_fcfa': 60000,
    'settlements_fcfa': 0,
    'corrections_fcfa': 0,
  },
  'balance_fcfa': balance,
  'available_fcfa': balance > 0 ? balance : 0,
  'debt_fcfa': balance < 0 ? -balance : 0,
  'orders': [
    {
      'number': 'BB-000087',
      'date': '2026-11-03T10:00:00Z',
      'sales_fcfa': 12000,
      'commission_fcfa': 600,
      'delivery_fcfa': 1000,
      'methods': ['orange_money'],
    },
  ],
  'payouts': [
    {'number': 'VR-000014', 'date': '2026-11-10T10:00:00Z', 'method': 'orange_money', 'amount_fcfa': 35000},
  ],
};

ShopSheetData _sheet({bool incomplete = false}) => ShopSheetData.fromJson({
  'owner': {
    'name': incomplete ? null : 'Ouédraogo Awa',
    'email': 'awa@test.bf',
    'phone': '+22670000001',
    'incomplete': incomplete,
  },
  'figures': {
    'sales_fcfa': 245000,
    'orders': 18,
    'commission_fcfa': 9800,
    'rating': 4.6,
    'reviews': 12,
    'cancelled': 1,
    'orders_total': 19,
    'returns': 0,
  },
  'stockouts': [
    {'id': 'p1', 'name': 'Robe pagne'},
  ],
  'statements': [
    {'month': '2026-12-01', 'complete': false, 'sales_fcfa': 0},
    {'month': '2026-11-01', 'complete': true, 'sales_fcfa': 86500},
  ],
  'history': [
    {
      'at': '2026-12-20T10:00:00Z',
      'kind': 'commission',
      'data': {'commission_rate': 4},
      'by': 'Kaboré Moussa',
    },
    {'at': '2026-12-02T10:00:00Z', 'kind': 'opened', 'data': null, 'by': 'Ouédraogo Awa'},
  ],
});

void main() {
  test('relevé : solde du début du mois + mouvements = solde de fin de mois (mêmes lignes que le Web)', () {
    final s = Statement.fromJson(_statement());
    expect(s.movement, 86500 + 6000 - 4325 - 18000 - 60000);
    final lines = s.lines;
    expect(lines.first.label, 'Solde au 01/11/2026');
    expect(lines.first.amount, 2500);
    expect(lines.where((l) => !l.total).fold<int>(0, (a, l) => a + l.amount), 12675);
    expect(lines.last.label, 'Argent du vendeur au 30/11/2026');
    expect(lines.map((l) => l.label), isNot(contains('Retours remboursés')));
    expect(s.filename, 'burkibuy-releve-awa-mode-2026-11.pdf');
    final due = Statement.fromJson(_statement(balance: -4000, returns: -5000));
    expect(due.lines.last.label, 'Somme due à BurkiBuy au 30/11/2026');
    expect(due.lines.last.amount, 4000);
    expect(due.lines.map((l) => l.label), contains('Retours remboursés'));
    expect(statementMonthLabel(DateTime(2026, 2)), 'février 2026');
  });

  testWidgets('relevé : le PDF se construit', (tester) async {
    final bytes = await tester.runAsync(() => buildStatementPdf(Statement.fromJson(_statement())));
    expect(bytes, isNotNull);
    expect(String.fromCharCodes(bytes!.take(5)), '%PDF-');
  });

  test('historique : libellés', () {
    final h = _sheet().history;
    expect(h.first.line.title, 'Commission propre : 4 %');
    expect(h.first.line.detail, 'Par Kaboré Moussa');
    expect(h.last.line.title, 'Boutique ouverte');
  });

  Future<void> pump(WidgetTester tester, ShopSheetData data) async {
    await tester.binding.setSurfaceSize(const Size(390, 2400));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      ProviderScope(
        overrides: [shopSheetProvider.overrideWith((ref, key) async => data)],
        child: const MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(child: ShopSheetSection(shopId: 's1', ownRate: 4)),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('fiche d’une boutique : chiffres, ruptures, relevés, historique', (tester) async {
    await pump(tester, _sheet());
    expect(find.text('Robe pagne'), findsOneWidget);
    expect(find.text('4,6 / 5'), findsOneWidget);
    expect(find.text('Taux 4 %'), findsOneWidget);
    expect(find.byKey(const ValueKey('statement-2026-11-01')), findsOneWidget);
    expect(find.text('En cours'), findsOneWidget);
    expect(find.text('Commission propre : 4 %'), findsOneWidget);
    expect(find.byKey(const ValueKey('owner-incomplete')), findsNothing);
  });

  testWidgets('fiche d’une boutique : propriétaire sans nom, son adresse et son téléphone', (tester) async {
    await pump(tester, _sheet(incomplete: true));
    expect(find.text('Propriétaire : nom pas encore donné'), findsOneWidget);
    expect(find.text('awa@test.bf · +22670000001'), findsOneWidget);
    expect(find.text('Profil incomplet'), findsOneWidget);
  });
}
