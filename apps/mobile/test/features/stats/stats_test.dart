import 'dart:convert';

import 'package:archive/archive.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:burkibuy/core/supabase/providers.dart';
import 'package:burkibuy/features/admin/presentation/peek_panels.dart';
import 'package:burkibuy/features/profile/data/profile_repository.dart';
import 'package:burkibuy/features/profile/presentation/profile_providers.dart';
import 'package:burkibuy/features/stats/data/loyalty_stats.dart';
import 'package:burkibuy/features/stats/data/profit.dart';
import 'package:burkibuy/features/stats/data/stats.dart';
import 'package:burkibuy/features/stats/data/stats_export.dart';
import 'package:burkibuy/features/stats/data/market_stats.dart';
import 'package:burkibuy/features/stats/presentation/stats_page.dart';

class _Repo extends Mock implements StatsRepository {}

/// Mêmes données que la console Web (apps/admin_web/src/features/stats/fixture.ts).
Map<String, dynamic> json({bool finance = true, bool people = true}) => {
  'from': '2026-12-10',
  'to': '2026-12-16',
  'prev_from': '2026-12-03',
  'prev_to': '2026-12-09',
  'group': 'day',
  'can_finance': finance,
  'can_people': people,
  'stock_alerts': {'count': 3, 'out': 1},
  'current': {
    'orders': 10,
    'cancelled': 1,
    'ordered_fcfa': 90000,
    'cashed_fcfa': 66000,
    'items_sold': 20,
    'active_customers': 8,
    'new_customers': 3,
    'returning_customers': 4,
    'guest_customers': 2,
    'confirm_minutes': 38,
    'handover_days': 1.6,
    'proofs_reviewed': 10,
    'proofs_fast': 9,
    'returns': 1,
    'reviews': 4,
    'reviewers': 4,
    'rating': 4.6,
  },
  'previous': {
    'orders': 8,
    'cancelled': 1,
    'ordered_fcfa': 80000,
    'cashed_fcfa': 60000,
    'items_sold': 15,
    'active_customers': 7,
    'new_customers': 2,
    'returning_customers': 3,
    'guest_customers': 1,
    'confirm_minutes': 50,
    'handover_days': 2,
    'proofs_reviewed': 5,
    'proofs_fast': 4,
    'returns': 0,
    'reviews': 2,
    'reviewers': 2,
    'rating': 4.4,
  },
  'series': [
    for (var i = 0; i < 7; i++)
      {
        'at': '2026-12-${10 + i}',
        'orders': i == 3 ? 4 : 1,
        'ordered_fcfa': finance ? (i == 3 ? 36000 : 9000) : null,
        'cashed_fcfa': finance ? (i == 3 ? 30000 : 6000) : null,
      },
  ],
  'by_method': finance ? {'cash': 40000, 'orange_money': 20000, 'moov_money': 6000} : null,
  'outstanding_fcfa': finance ? 24000 : null,
  'handed_over_unpaid_fcfa': finance ? 5000 : null,
  'by_category': [
    {'name': 'T-shirts', 'quantity': 15, 'amount_fcfa': finance ? 70000 : null},
    {'name': 'Sacs', 'quantity': 5, 'amount_fcfa': finance ? 20000 : null},
  ],
  'top_products': [
    {
      'product_id': 'p1',
      'name': 'T-shirt Burkina Fière',
      'quantity': 12,
      'amount_fcfa': 54000,
      'previous_quantity': 10,
    },
    {'product_id': 'p2', 'name': 'Tote bag BurkiBuy', 'quantity': 5, 'amount_fcfa': 20000, 'previous_quantity': 2},
  ],
  'fulfillment': {'delivery': 6, 'pickup': 3},
  'districts': [
    {'name': 'Gounghin', 'orders': 3},
    {'name': 'Pissy', 'orders': 2},
  ],
  'heatmap': [
    {'dow': 6, 'slot': 6, 'orders': 3},
    {'dow': 1, 'slot': 4, 'orders': 1},
  ],
  'cancel_reason': 'Client injoignable',
  'new_by_week': [
    for (var i = 0; i < 8; i++) {'week': '2026-10-${(i + 10).toString()}', 'customers': i},
  ],
  'habits': {
    'days_between_orders': 23,
    'orders_per_customer': 1.3,
    'basket_new_fcfa': 7900,
    'basket_returning_fcfa': 9600,
  },
  'top_customers': people
      ? [
          {'id': 'c1', 'name': 'Ouédraogo Mariam', 'orders': 3, 'amount_fcfa': 41000},
          {'id': 'c2', 'name': 'Zongo Awa', 'orders': 2, 'amount_fcfa': 18000},
          // Client sans nom (fiche créée par la boutique) : la page s'affiche quand même.
          {'id': 'c4', 'name': null, 'orders': 1, 'amount_fcfa': 5000},
        ]
      : null,
  'to_relaunch': people
      ? [
          {'id': 'c3', 'name': 'Traoré Boukary', 'orders': 3, 'days': 74, 'whatsapp': '+22670000003'},
        ]
      : null,
  'dues': people && finance
      ? [
          {
            'order_id': 'o1',
            'number': 'BB-000128',
            'name': 'Kaboré Ousmane',
            'status': 'delivered',
            'balance_fcfa': 5000,
          },
        ]
      : null,
};

final loyaltyQueries = <({DateTime from, DateTime to})>[];

Map<String, dynamic> _lp(int earned, int withPoints, int orders) => {
  'earned': earned,
  'used': 640,
  'expired': 0,
  'removed': 12,
  'adjusted': 0,
  'from_amount': 800,
  'from_orders': 200,
  'from_bonus': 50,
  'from_adjust': 10,
  'discount_fcfa': 6400,
  'orders_with_points': withPoints,
  'orders': orders,
};

final loyaltyJson = <String, dynamic>{
  'from': '2026-11-17',
  'to': '2026-12-16',
  'enabled': true,
  'point_value': 10,
  'current': _lp(1060, 6, 24),
  'previous': _lp(900, 4, 20),
  'held': 2380,
  'customers_with_points': 18,
  'customers_can_spend': 9,
  'expiring_soon': 120,
  'notice_days': 30,
  'daily': null,
  'customers': [
    {'id': 'c1', 'name': null, 'used': 320, 'balance': 40, 'discount_fcfa': 3200},
  ],
  'basket_with_points': 18500,
  'basket_without_points': 14200,
  'returning': {'earners': 10, 'returned': 6},
  'days_between_orders': 21.4,
};

void main() {
  group('calculs (mêmes règles que la console Web)', () {
    final s = Stats.fromJson(json());

    test('client sans nom : « Client sans nom »', () => expect(s.topCustomers!.last.name, 'Client sans nom'));

    test('périodes', () {
      final now = DateTime(2026, 12, 16, 15);
      expect(StatsPeriod.week.range(now), (DateTime(2026, 12, 10), DateTime(2026, 12, 16)));
      expect(StatsPeriod.lastMonth.range(now), (DateTime(2026, 11), DateTime(2026, 11, 30)));
      expect(StatsPeriod.thisWeek.range(now), (DateTime(2026, 12, 14), DateTime(2026, 12, 16)));
      expect(defaultGroup(DateTime(2026), DateTime(2026, 12, 16)), StatsGroup.month);
    });

    test('évolutions', () {
      expect(trend(110, 100), (text: '+10 %', dir: 1, good: true));
      expect(trend(4, 6, TrendKind.pts, true), (text: '−2 pts', dir: -1, good: true));
      expect(trend(1.6, 2, TrendKind.days, true)?.text, '−0,4 j');
      expect(trend(5, 0), isNull);
      expect(fmt(66000), '66 000');
    });

    test('moyens, heures fortes', () {
      expect(
        [for (final m in methods(s)) (m.label, m.share)],
        [('Espèces', 61), ('Orange Money', 30), ('Moov Money', 9)],
      );
      expect(peak(s), (day: 'Samedi', slot: '18 h', orders: 3));
    });

    test('rapport', () {
      final r = buildReport(s, 'Ce mois');
      expect(r.headline, 'Ce mois : l’encaissé progresse de 10 %.');
      expect(r.strengths.first, 'Encaissé en hausse de 10 % : 66 000 F, soit 73 % du commandé.');
      expect(r.strengths, contains('Tote bag BurkiBuy progresse de 150 %.'));
      expect(r.watch.first, '24 000 F restent à encaisser, dont 5 000 F de commandes déjà remises.');
      expect(r.watch[1], '3 articles sous leur seuil, dont 1 épuisé.');
      expect(r.brief, contains(('Meilleur jour', 'Dimanche 13')));
      final noFinance = buildReport(Stats.fromJson(json(finance: false)), '7 jours');
      expect(noFinance.headline, '7 jours : 2 commandes de plus que la période précédente.');
      expect(
        jsonEncode([noFinance.strengths, noFinance.watch, noFinance.brief.map((b) => b.$2).toList()]),
        isNot(matches(RegExp(r'\d F\b'))),
      );
    });

    test('classeur : un onglet par partie choisie', () {
      final titles = [for (final x in statsSheets(s, StatsPart.defaults)) x.title];
      expect(titles, [
        'Chiffres clés',
        'Rapidité et qualité',
        'Jours et heures',
        'Évolution',
        'Catégories',
        'Articles',
        'Moyens de paiement',
        'Remise et quartiers',
        'Clients',
        'Meilleurs clients',
        'À relancer',
        'Reste à payer',
      ]);
      final zip = ZipDecoder().decodeBytes(
        buildStatsWorkbook(
          s,
          {StatsPart.methods, StatsPart.orders},
          orders: [
            {
              'number': 'BB-000001',
              'day': '2026-12-15',
              'customer': 'Zongo Awa',
              'status': 'approved',
              'fulfillment': 'pickup',
              'ordered_fcfa': 15000,
              'paid_fcfa': 4000,
              'balance_fcfa': 11000,
            },
          ],
        ),
      );
      final workbook = utf8.decode(zip.findFile('xl/workbook.xml')!.content as List<int>);
      expect(workbook, contains('name="Moyens de paiement"'));
      expect(workbook, contains('name="Détail des commandes"'));
      expect(zip.findFile('xl/worksheets/sheet2.xml'), isNotNull);
      final sheet2 = utf8.decode(zip.findFile('xl/worksheets/sheet2.xml')!.content as List<int>);
      expect(sheet2, contains('Confirmée'));
    });

    test('rapport PDF', () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      final bytes = await buildStatsReportPdf(s, 'Ce mois', author: 'Koura Moussa', now: DateTime(2026, 12, 16));
      expect(String.fromCharCodes(bytes.take(5)), '%PDF-');
    });
  });

  group('écran', () {
    late _Repo repo;
    setUpAll(() {
      registerFallbackValue(DateTime(2026));
      registerFallbackValue(StatsGroup.day);
    });
    setUp(() {
      repo = _Repo();
      loyaltyQueries.clear();
      marketQueries.clear();
    });

    Future<GoRouter> pump(WidgetTester tester, Set<String> perms, {bool finance = true}) async {
      tester.view.physicalSize = const Size(1080, 5600);
      tester.view.devicePixelRatio = 2.5;
      addTearDown(tester.view.reset);
      when(() => repo.load(any(), any(), any())).thenAnswer((_) async => Stats.fromJson(json(finance: finance)));
      final router = GoRouter(
        initialLocation: AdminStatsPage.route,
        routes: [
          GoRoute(
            path: AdminStatsPage.route,
            builder: (_, _) => AdminStatsPage(now: DateTime(2026, 12, 16)),
          ),
          GoRoute(path: '/admin/commandes/:id', builder: (_, s) => Text('commande ${s.pathParameters['id']}')),
        ],
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            statsRepositoryProvider.overrideWithValue(repo),
            profitProvider.overrideWith((ref, q) async => Profit.fromJson(_profitJson)),
            marketStatsProvider.overrideWith((ref, q) async {
              marketQueries.add(q);
              return MarketStats.fromJson(_marketJson(finance: perms.contains('stats.finance')));
            }),
            loyaltyStatsProvider.overrideWith((ref, q) async {
              loyaltyQueries.add(q);
              return LoyaltyStats.fromJson(loyaltyJson);
            }),
            myPermissionsProvider.overrideWith((ref) async => perms),
            orderPeekProvider.overrideWith(
              (ref, id) async => {
                'id': id,
                'number': 'BB-000128',
                'status': 'delivered',
                'fulfillment': 'pickup',
                'created_at': '2026-12-10T10:00:00Z',
                'total_fcfa': 9000,
                'paid_fcfa': 4000,
                'articles': 2,
                'thumbs': <String>[],
              },
            ),
            profileProvider.overrideWith((ref) async => const Profile(firstName: 'Moussa', lastName: 'Koura')),
          ],
          child: MaterialApp.router(routerConfig: router),
        ),
      );
      await tester.pumpAndSettle();
      return router;
    }

    testWidgets('Ventes : encaissé mis en avant, évolutions, moyens, articles, heures fortes', (tester) async {
      await pump(tester, {'stats.read', 'stats.finance', 'customers.read'});
      expect(
        find.descendant(of: find.byKey(const ValueKey('stats-hero')), matching: find.text('66 000 F')),
        findsOneWidget,
      );
      expect(find.text('Encaissé par moyen'), findsOneWidget);
      expect(find.text('T-shirt Burkina Fière'), findsOneWidget);
      expect(find.text('1 · Client injoignable'), findsOneWidget);
      expect(find.text('Le samedi vers 18 h concentre le plus de commandes.'), findsOneWidget);
      verify(() => repo.load(DateTime(2026, 12, 10), DateTime(2026, 12, 16), StatsGroup.day)).called(1);
      await tester.tap(find.byKey(const ValueKey('group-week')));
      await tester.pumpAndSettle();
      verify(() => repo.load(DateTime(2026, 12, 10), DateTime(2026, 12, 16), StatsGroup.week)).called(1);
    });

    testWidgets('Gain de BurkiBuy (lot C4) : commission + marge boutique − dépenses, coût inconnu, rapport', (
      tester,
    ) async {
      await pump(tester, {'stats.read', 'stats.finance'});
      expect(find.text('Gain'), findsOneWidget, reason: 'onglet renommé');
      await tester.tap(find.byKey(const ValueKey('stats-tab-profit')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('profit-card')), findsOneWidget);
      expect(find.text('72 800 F'), findsOneWidget);
      expect(find.text('+14 % sur la période d’avant'), findsOneWidget);
      expect(find.text('Sur 240 000 F de ventes des vendeurs'), findsOneWidget);
      expect(find.text('+ 12 000 F'), findsOneWidget);
      expect(find.text('302 000 F − 171 200 F'), findsOneWidget);
      expect(find.text('+ 130 800 F'), findsOneWidget);
      expect(find.text('− 58 000 F'), findsOneWidget);
      expect(find.byKey(const ValueKey('profit-unknown')), findsOneWidget);
      expect(find.text('Articles les plus rentables (boutique BurkiBuy)'), findsOneWidget);
      expect(find.text('coût inconnu'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('stats-tab-report')));
      await tester.pumpAndSettle();
      expect(find.text('Marge brute'), findsOneWidget);
      expect(find.text('Gain de BurkiBuy'), findsOneWidget, reason: 'chiffre clé du rapport');
      expect(find.text('Marge brute en hausse de 2 points.'), findsOneWidget);
    });

    testWidgets('P2-B : sans stats.finance, pas d’onglet Gain', (tester) async {
      await pump(tester, {'stats.read'}, finance: false);
      expect(find.byKey(const ValueKey('stats-tab-profit')), findsNothing);
    });

    testWidgets('Place de marché (lot C4) : ventes, argent, boutiques, qualité, paiement', (tester) async {
      await pump(tester, {'stats.read', 'stats.finance'});
      await tester.tap(find.byKey(const ValueKey('stats-tab-market')));
      await tester.pumpAndSettle();
      expect(marketQueries.last, (from: DateTime(2026, 11, 17), to: DateTime(2026, 12, 16)));
      expect(find.text('1 245 000 F'), findsOneWidget);
      expect(find.text('Taux moyen 5,0 %'), findsOneWidget);
      expect(find.text('22 % des ventes'), findsOneWidget);
      expect(find.byKey(const ValueKey('market-money')), findsOneWidget);
      expect(find.text('12 400 F'), findsOneWidget);
      expect(find.text('2 boutiques'), findsOneWidget);
      expect(find.text('3 annulées sur 8 · 2 retards'), findsOneWidget);
      expect(find.text('Annulations'), findsOneWidget);
      expect(find.text('Signalements'), findsOneWidget);
      expect(find.text('1 h 40'), findsOneWidget);
      expect(find.text('À la commande 58 %'), findsOneWidget);
      expect(find.text('À la livraison 42 %'), findsOneWidget);
      await tester.dragUntilVisible(
        find.byKey(const ValueKey('period-lastMonth')),
        find.byKey(const ValueKey('period-week')),
        const Offset(-120, 0),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('period-lastMonth')));
      await tester.pumpAndSettle();
      expect(marketQueries.last, (from: DateTime(2026, 11), to: DateTime(2026, 11, 30)));
    });

    testWidgets('Place de marché sans stats.finance : ni argent ni commission', (tester) async {
      await pump(tester, {'stats.read'}, finance: false);
      await tester.tap(find.byKey(const ValueKey('stats-tab-market')));
      await tester.pumpAndSettle();
      expect(find.text('1 245 000 F'), findsOneWidget);
      expect(find.byKey(const ValueKey('market-money')), findsNothing);
      expect(find.text('Commission'), findsNothing);
    });

    testWidgets('Place de marché : réservée à « Tableaux de bord »', (tester) async {
      await pump(tester, {'orders.read'}, finance: false);
      expect(find.byKey(const ValueKey('stats-tab-market')), findsNothing);
    });

    testWidgets('sans stats.finance : aucun montant', (tester) async {
      await pump(tester, {'orders.read'}, finance: false);
      expect(find.byKey(const ValueKey('stats-hero')), findsNothing);
      expect(find.text('Encaissé par moyen'), findsNothing);
      expect(find.textContaining(RegExp(r'\d F\b')), findsNothing);
    });

    testWidgets('Clients : à relancer, reste à payer : aperçu de la commande puis ouverture', (tester) async {
      final router = await pump(tester, {'stats.read', 'stats.finance', 'customers.read', 'orders.read'});
      await tester.tap(find.byKey(const ValueKey('stats-tab-clients')));
      await tester.pumpAndSettle();
      verify(() => repo.load(DateTime(2026, 11, 17), DateTime(2026, 12, 16), StatsGroup.day)).called(1);
      expect(find.text('Taux de réachat'), findsOneWidget);
      expect(find.byKey(const ValueKey('relaunch-c3')), findsOneWidget);
      // Appui sur la commande : carte d'aperçu (D106), puis « Ouvrir la commande ».
      await tester.tap(find.byKey(const ValueKey('peek-order-o1')));
      await tester.pumpAndSettle();
      expect(find.text('Commande BB-000128'), findsOneWidget);
      expect(find.textContaining('reste 5'), findsOneWidget);
      await tester.tap(find.text('Ouvrir la commande'));
      await tester.pumpAndSettle();
      expect(router.state.uri.toString(), '/admin/commandes/o1');
    });

    testWidgets('Rapport : titre construit sur les chiffres, bouton de partage', (tester) async {
      await pump(tester, {'stats.read', 'stats.finance', 'stock.read', 'customers.read'});
      await tester.tap(find.byKey(const ValueKey('stats-tab-report')));
      await tester.pumpAndSettle();
      expect(find.text('Ce mois : l’encaissé progresse de 10 %.'), findsOneWidget);
      expect(find.text('3 articles sous leur seuil, dont 1 épuisé.'), findsOneWidget);
      expect(find.text('Édité par Koura Moussa'), findsOneWidget);
      expect(find.byKey(const ValueKey('stats-share-pdf')), findsOneWidget);
    });

    testWidgets('Export : Excel ou PDF, parties cochées, détail des commandes avec les montants', (tester) async {
      await pump(tester, {'stats.read', 'stats.finance'});
      await tester.tap(find.byKey(const ValueKey('stats-export')));
      await tester.pumpAndSettle();
      expect(find.text('Exporter les statistiques'), findsOneWidget);
      for (final p in StatsPart.values) {
        expect(find.byKey(ValueKey('part-${p.name}')), findsOneWidget);
      }
      final orders = tester.widget<CheckboxListTile>(find.byKey(const ValueKey('part-orders')));
      expect(orders.value, isFalse, reason: 'détail des commandes décoché par défaut');
      await tester.tap(find.byKey(const ValueKey('export-pdf')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('export-go')), findsOneWidget);
    });

    testWidgets('Fidélité (FI-2) : chiffres clés, origine des points, effet, clients', (tester) async {
      await pump(tester, {'stats.read', 'stats.finance'});
      await tester.tap(find.byKey(const ValueKey('stats-tab-loyalty')));
      await tester.pumpAndSettle();
      expect(loyaltyQueries.last, (from: DateTime(2026, 11, 17), to: DateTime(2026, 12, 16)));
      expect(find.text('Points gagnés'), findsOneWidget);
      expect(find.text(fmt(1060)), findsOneWidget);
      expect(find.text('25 %'), findsOneWidget);
      expect(find.text('D’où viennent les points'), findsOneWidget);
      expect(find.text('Retirés après un retour : 12 points.'), findsOneWidget);
      expect(find.text('60 %'), findsOneWidget, reason: '6 clients revenus sur 10');
      expect(find.text('21 jours'), findsOneWidget);
      expect(find.text('Client sans nom'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('period-week')));
      await tester.pumpAndSettle();
      expect(loyaltyQueries.last, (from: DateTime(2026, 12, 10), to: DateTime(2026, 12, 16)));
      expect(loyaltyQueries.length, 2);
    });

    testWidgets('sans permission : page fermée', (tester) async {
      await pump(tester, {'catalog.manage'});
      expect(find.textContaining('Cette page demande la permission'), findsOneWidget);
      verifyNever(() => repo.load(any(), any(), any()));
    });
  });
}

const _profitPeriod = {
  'sales_fcfa': 318500,
  'orders': 38,
  'delivery_fees_fcfa': 0,
  'items_sales_fcfa': 318500,
  'known_sales_fcfa': 302000,
  'unknown_sales_fcfa': 16500,
  'unknown_pieces': 6,
  'pieces': 102,
  'cost_fcfa': 171200,
  'gross_margin_fcfa': 130800,
  'margin_pct': 43.3,
  'expenses_fcfa': 58000,
  'expenses_count': 6,
  'profit_fcfa': 72800,
  'commission_fcfa': 12000,
  'seller_sales_fcfa': 240000,
  'by_category': [
    {'name': 'T-shirts', 'sales_fcfa': 268000, 'margin_fcfa': 108600, 'margin_pct': 40.5},
  ],
  'products': [
    {
      'id': 'p1',
      'name': 'T-shirt Burkina Fière',
      'thumb': null,
      'pieces': 32,
      'sales_fcfa': 128000,
      'margin_fcfa': 56100,
      'margin_pct': 43.8,
      'unknown': false,
    },
    {
      'id': 'p5',
      'name': 'T-shirt Wend Kuuni',
      'thumb': null,
      'pieces': 4,
      'sales_fcfa': 14000,
      'margin_fcfa': null,
      'margin_pct': null,
      'unknown': true,
    },
  ],
  'unknown_products': [
    {'id': 'p5', 'name': 'T-shirt Wend Kuuni'},
  ],
  'expenses_by_category': [
    {'name': 'Loyer', 'amount_fcfa': 35000},
  ],
};

final _profitJson = <String, dynamic>{
  'from': '2026-12-01',
  'to': '2026-12-16',
  'prev_from': '2026-11-15',
  'prev_to': '2026-11-30',
  'margin_drop_pts': 5,
  'current': _profitPeriod,
  'previous': {..._profitPeriod, 'margin_pct': 41.3, 'profit_fcfa': 63800},
};

final marketQueries = <({DateTime from, DateTime to})>[];

Map<String, dynamic> _marketJson({required bool finance}) => {
  'from': '2026-11-17',
  'to': '2026-12-16',
  'can_finance': finance,
  'sales': {
    'total_fcfa': 1245000,
    'orders': 86,
    'seller_sales_fcfa': 966000,
    'platform_sales_fcfa': 279000,
    'platform_share_pct': 22,
    if (finance) 'commission_fcfa': 48300,
    if (finance) 'rate_pct': 5,
  },
  'money': finance
      ? {
          'cashed_platform_fcfa': 812000,
          'cashed_sellers_fcfa': 433000,
          'for_sellers_fcfa': 186500,
          'debt_fcfa': 12400,
          'debtors': 2,
        }
      : null,
  'shops': {
    'active': 14,
    'new': 3,
    'suspended': 1,
    'top': [
      {'id': 's1', 'name': 'Awa Mode', 'city': 'Ouagadougou', 'orders': 21, if (finance) 'sales_fcfa': 245000},
    ],
    'watch': [
      {'id': 's2', 'name': 'Chez Mariam', 'released': 8, 'cancelled': 3, 'late': 2, 'reports': 0},
      {'id': 's3', 'name': 'Bobo Chaussures', 'released': 4, 'cancelled': 0, 'late': 0, 'reports': 2},
    ],
  },
  'quality': {
    'confirm_minutes': 100,
    'confirmed_orders': 80,
    'released': 96,
    'cancelled_by_sellers': 4,
    'handed': 86,
    'receipts_confirmed': 61,
    'proofs': 45,
    'proofs_within_hour': 40,
    'payouts': 15,
    'payouts_on_time': 14,
    'payout_hours': 24,
  },
  'payment': {'pay_first': 58, 'on_delivery': 42},
};
