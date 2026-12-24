import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:burkibuy/features/loyalty/data/loyalty_repository.dart';
import 'package:burkibuy/features/loyalty/presentation/home_points_banner.dart';
import 'package:burkibuy/features/loyalty/presentation/my_points_page.dart';
import 'package:burkibuy/features/loyalty/presentation/staff_loyalty_picker.dart';
import 'package:burkibuy/features/orders/data/admin_orders_repository.dart';
import 'package:burkibuy/features/pricing/data/pricing_repository.dart' show fcfa;
import 'package:burkibuy/features/stats/data/loyalty_stats.dart';

const _cfg = LoyaltyConfig();

Map<String, dynamic> _period(int earned, int used, int discount, int withPoints, int orders) => {
  'earned': earned,
  'used': used,
  'expired': 0,
  'removed': 12,
  'adjusted': 0,
  'from_amount': 800,
  'from_orders': 200,
  'from_bonus': 50,
  'from_adjust': 10,
  'discount_fcfa': discount,
  'orders_with_points': withPoints,
  'orders': orders,
};

void main() {
  test('brouillon de commande : points retirés du total, envoyés seulement pour un client connu', () {
    const line = NewOrderLine(productId: 'p1', productName: 'T-shirt', variantId: 'v1', quantity: 1, totalFcfa: 6000);
    const reward = (variantId: 'v1', points: 200, tier: null);
    final d = const NewOrderDraft(
      phone: '70000001',
      lastName: 'Ouédraogo',
    ).copyWith(lines: [line], reward: () => reward, pointsOff: 2000);
    expect(d.total, 4000);
    expect(d.toParams()['p_loyalty'], isNull);
    final known = d.copyWith(customerId: () => 'c1');
    expect(known.toParams()['p_loyalty'], {'variant_id': 'v1', 'points': 200});
    expect(staffRewardParam((variantId: 'v1', points: 100, tier: 1)), {'variant_id': 'v1', 'points': 100, 'tier': 1});
  });

  test('récompense par défaut : le plus de points possible, plafond de l’article, paliers', () {
    expect(defaultStaffReward(_cfg, 6000, 'v1', 320), (variantId: 'v1', points: 320, tier: null));
    expect(defaultStaffReward(_cfg, 2000, 'v1', 320)?.points, 200);
    expect(defaultStaffReward(_cfg, 6000, 'v1', 30), isNull);
    const tiers = LoyaltyConfig(mode: 'tiers');
    expect(defaultStaffReward(tiers, 6000, 'v1', 320), (variantId: 'v1', points: 250, tier: 2));
    expect(staffRewardDiscount(_cfg, 6000, (variantId: 'v1', points: 320, tier: null)), 3200);
    expect(minPointsOf(tiers), 100);
  });

  Future<List<StaffReward?>> pumpPicker(WidgetTester tester, int available, {StaffReward? value}) async {
    final changes = <StaffReward?>[];
    var current = value;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, set) => StaffLoyaltyPicker(
              config: _cfg,
              available: available,
              customer: 'Awa',
              lines: const [
                (variantId: 'v1', name: 'T-shirt', detail: 'Noir · M', unit: 6000),
                (variantId: 'v2', name: 'Casquette', detail: '', unit: 2500),
              ],
              value: current,
              onChanged: (r) {
                changes.add(r);
                set(() => current = r);
              },
            ),
          ),
        ),
      ),
    );
    return changes;
  }

  testWidgets('équipe : points du client sur l’article le plus cher, réglage, changement d’article', (tester) async {
    final changes = await pumpPicker(tester, 320);
    expect(find.text('Awa a 320 points (${fcfa(3200)}).'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('staff-loyalty-toggle')));
    await tester.pump();
    expect(changes.last, (variantId: 'v1', points: 320, tier: null));
    expect(find.text('−${fcfa(3200)} sur cet article'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('staff-loyalty-minus')));
    await tester.pump();
    expect(changes.last?.points, 310);
    await tester.tap(find.byKey(const ValueKey('staff-loyalty-line-v2')));
    await tester.pump();
    // La casquette (2 500 F) plafonne à 250 points.
    expect(changes.last, (variantId: 'v2', points: 250, tier: null));
    await tester.tap(find.byKey(const ValueKey('staff-loyalty-toggle')));
    await tester.pump();
    expect(changes.last, isNull);
  });

  testWidgets('équipe : solde trop faible, interrupteur bloqué', (tester) async {
    final changes = await pumpPicker(tester, 30);
    expect(find.text('Awa a 30 points : utilisables à partir de 50.'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('staff-loyalty-toggle')));
    await tester.pump();
    expect(changes, isEmpty);
  });

  LoyaltySummary summary({int balance = 320, bool canSpend = true}) => LoyaltySummary.fromJson({
    'enabled': true,
    'balance': balance,
    'completed_orders': 3,
    'can_spend': canSpend,
    'can_adjust': false,
    'config': _cfg.toJson(),
    'next_expiry': null,
    'pending': const [],
    'history': const [],
  });

  Future<GoRouter> pumpBanner(WidgetTester tester, LoyaltySummary s) async {
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (_, _) => const Scaffold(body: HomePointsBanner()),
        ),
        GoRoute(path: MyPointsPage.route, builder: (_, _) => const Text('mes points')),
      ],
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [myLoyaltyProvider.overrideWith((ref) async => s)],
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await tester.pumpAndSettle();
    return router;
  }

  testWidgets('accueil : « Vous avez N points » ouvre Mes points', (tester) async {
    final router = await pumpBanner(tester, summary());
    expect(find.text('Vous avez 320 points'), findsOneWidget);
    expect(find.textContaining(fcfa(3200), findRichText: true), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('home-points')));
    await tester.pumpAndSettle();
    expect(router.state.uri.toString(), MyPointsPage.route);
  });

  testWidgets('accueil : rien tant que les points ne sont pas utilisables', (tester) async {
    await pumpBanner(tester, summary(balance: 30));
    expect(find.byKey(const ValueKey('home-points')), findsNothing);
    await pumpBanner(tester, summary(canSpend: false));
    expect(find.byKey(const ValueKey('home-points')), findsNothing);
  });

  test('statistiques Fidélité : lecture, client sans nom, part des commandes, classeur', () {
    final s = LoyaltyStats.fromJson({
      'from': '2026-11-17',
      'to': '2026-12-16',
      'enabled': true,
      'point_value': 10,
      'current': _period(1060, 640, 6400, 6, 24),
      'previous': _period(900, 400, 4000, 4, 20),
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
    });
    expect(s.current.sharePct, 25);
    expect(s.previous.sharePct, 20);
    expect(s.customers.single.name, 'Client sans nom');
    expect(s.returned, 6);
    expect(buildLoyaltyWorkbook(s, 'fidelite').isNotEmpty, isTrue);
  });
}
