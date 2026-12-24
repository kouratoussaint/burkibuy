import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:burkibuy/design_system/components/mm_toast.dart';
import 'package:burkibuy/features/loyalty/data/loyalty_repository.dart';
import 'package:burkibuy/features/loyalty/presentation/admin_loyalty.dart';
import 'package:burkibuy/features/loyalty/presentation/my_points_page.dart';

class _Repo extends Mock implements LoyaltyRepository {}

LoyaltySummary _summary({bool canAdjust = false}) => LoyaltySummary.fromJson({
  'enabled': true,
  'balance': 320,
  'completed_orders': 3,
  'can_spend': true,
  'can_adjust': canAdjust,
  'config': const LoyaltyConfig().toJson(),
  'next_expiry': {'date': '2027-11-15T10:00:00Z', 'points': 38},
  'pending': [
    {'order_id': 'o1', 'number': 'MM-000131', 'points': 15},
  ],
  'history': [
    {
      'id': 2,
      'kind': 'used',
      'points': -200,
      'label': 'Réduction utilisée · MM-000104 (T-shirt Ouaga Vibes)',
      'order_number': 'MM-000104',
      'created_at': '2026-12-02T10:00:00Z',
      'balance': 288,
    },
    {
      'id': 1,
      'kind': 'earned',
      'points': 32,
      'label': 'Commande MM-000118 terminée',
      'order_number': 'MM-000118',
      'created_at': '2026-12-12T10:00:00Z',
      'balance': 320,
    },
  ],
});

void main() {
  setUpAll(() => registerFallbackValue(const LoyaltyConfig()));
  tearDown(MmToast.hide);

  test('calcul des points (même règle que le serveur) et plafond sur un article', () {
    const c = LoyaltyConfig();
    expect(c.pointsFor(27500, 5).total, 32);
    expect(const LoyaltyConfig(bonusPoints: 50).pointsFor(27500, 5).total, 82);
    expect(const LoyaltyConfig(amountMin: 30000).pointsFor(27500, 1).total, 5);
    expect(c.maxPointsFor(6000), 600);
    expect(const LoyaltyConfig(maxPct: 50).maxPointsFor(6000), 300);
    final back = LoyaltyConfig.fromJson(const LoyaltyConfig(mode: 'tiers', pointValue: 25).toJson());
    expect((back.mode, back.pointValue, back.tiers.length), ('tiers', 25, 4));
  });

  testWidgets('Mes points (FI-M-Points) : solde, règles, en attente, historique', (tester) async {
    tester.view.physicalSize = const Size(1080, 4000);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [myLoyaltyProvider.overrideWith((ref) async => _summary())],
        child: const MaterialApp(home: MyPointsPage()),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('320'), findsWidgets);
    expect(find.textContaining('+15 en attente · 38 expirent le 15/11/2027'), findsOneWidget);
    expect(find.text('Comment gagner des points'), findsOneWidget);
    expect(find.textContaining('Non cumulable avec un code promo'), findsOneWidget);
    expect(find.text('En attente'), findsOneWidget);
    expect(find.text('Réduction utilisée'), findsOneWidget);
    expect(find.textContaining('T-shirt Ouaga Vibes'), findsOneWidget);
    expect(find.text('−200'), findsOneWidget);
    expect(find.text('+32'), findsOneWidget);
  });

  testWidgets('console : ajustement avec motif obligatoire', (tester) async {
    final repo = _Repo();
    when(() => repo.customer('c1')).thenAnswer((_) async => _summary(canAdjust: true));
    when(() => repo.adjust('c1', -50, 'Erreur de saisie')).thenAnswer((_) async => 270);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [loyaltyRepositoryProvider.overrideWithValue(repo)],
        child: const MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(child: CustomerLoyaltyTile(userId: 'c1')),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('loyalty-adjust')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Retirer'));
    await tester.pump();
    expect(
      tester
          .widget<TextButton>(
            find.descendant(of: find.byKey(const ValueKey('adjust-save')), matching: find.byType(TextButton)),
          )
          .onPressed,
      isNull,
    );
    await tester.enterText(find.byKey(const ValueKey('adjust-reason')), 'Erreur de saisie');
    await tester.pump();
    expect(find.textContaining('Nouveau solde : 270 points'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('adjust-save')));
    await tester.pumpAndSettle();
    verify(() => repo.adjust('c1', -50, 'Erreur de saisie')).called(1);
  });

  testWidgets('console : réglages Fidélité, simulateur et enregistrement', (tester) async {
    final repo = _Repo();
    when(repo.settings).thenAnswer((_) async => const LoyaltyConfig());
    when(
      repo.overview,
    ).thenAnswer((_) async => {'points_held': 18420, 'value_fcfa': 184200, 'expiring_soon': 1260, 'notice_days': 30});
    when(() => repo.saveSettings(any())).thenAnswer((_) async {});
    tester.view.physicalSize = const Size(1080, 6000);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [loyaltyRepositoryProvider.overrideWithValue(repo)],
        child: const MaterialApp(home: Scaffold(body: AdminLoyaltySettingsView())),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('32 points'), findsOneWidget);
    expect(find.textContaining('soit 320 FCFA'), findsOneWidget);
    await tester.enterText(find.byKey(const ValueKey('fi-bonus_points')), '50');
    await tester.pump();
    expect(find.text('82 points'), findsOneWidget);
    expect(find.text('18\u202f420'), findsOneWidget);
    expect(find.text('points détenus'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('fi-save')));
    await tester.pumpAndSettle();
    final saved = verify(() => repo.saveSettings(captureAny())).captured.single as LoyaltyConfig;
    expect((saved.bonusPoints, saved.pointValue, saved.mode), (50, 10, 'value'));
  });
}
