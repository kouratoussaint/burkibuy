import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:burkibuy/core/feedback/feedback.dart';
import 'package:burkibuy/core/supabase/providers.dart';
import 'package:burkibuy/features/admin/data/console_settings.dart';
import 'package:burkibuy/features/catalog/presentation/shop/shop_providers.dart';
import 'package:burkibuy/features/loyalty/data/loyalty_repository.dart';
import 'package:burkibuy/features/orders/data/orders_repository.dart';
import 'package:burkibuy/features/orders/presentation/checkout_page.dart' show myOrdersProvider;
import 'package:burkibuy/features/orders/presentation/my_orders_section.dart';
import 'package:burkibuy/features/orders/presentation/order_detail_page.dart' show supportWhatsappProvider;
import 'package:burkibuy/features/returns/returns.dart' show myReturnsProvider;
import 'package:burkibuy/features/profile/data/profile_repository.dart';
import 'package:burkibuy/features/profile/presentation/account_tab.dart';
import 'package:burkibuy/features/profile/presentation/profile_providers.dart';

class _Fav extends FavoritesNotifier {
  @override
  Future<Set<String>> build() async => {'p1', 'p2', 'p3'};
}

OrderSummary _o(String id, String status, {int paid = 0, bool reviewed = false}) => OrderSummary.fromJson({
  'id': id,
  'number': 'BB-$id',
  'status': status,
  'fulfillment': 'delivery',
  'total_fcfa': 9000,
  'paid_fcfa': paid,
  'reviewed': reviewed,
  'created_at': '2026-12-15T10:00:00Z',
  'articles': 1,
});

void main() {
  testWidgets('Mon compte (design mixte) : compteurs, commandes par étape, réglages sur la page, panier', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1080, 3400);
    tester.view.devicePixelRatio = 2.6;
    addTearDown(tester.view.reset);
    String? stage;
    var openedOrders = 0;
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (_, _) => Scaffold(
            body: Consumer(
              builder: (context, ref, _) {
                ref.listen(orderStageRequestProvider, (_, s) => stage = s ?? stage);
                return AccountTab(onOpenOrders: () => openedOrders++);
              },
            ),
          ),
        ),
        GoRoute(path: FeedbackSettingsPage.route, builder: (_, _) => const FeedbackSettingsPage()),
      ],
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          currentUserEmailProvider.overrideWith((ref) => 'awa@test.bf'),
          myPermissionsProvider.overrideWith((ref) async => {'orders.read'}),
          profileProvider.overrideWith(
            (ref) async => const Profile(firstName: 'Awa', lastName: 'Zongo', whatsapp: '+22670000001'),
          ),
          myOrdersProvider.overrideWith(
            (ref) async => [
              _o('1', 'approved'),
              _o('2', 'out_for_delivery', paid: 9000),
              _o('3', 'delivered', paid: 9000),
              _o('4', 'delivered', paid: 9000, reviewed: true),
            ],
          ),
          favoritesProvider.overrideWith(_Fav.new),
          myLoyaltyProvider.overrideWith(
            (ref) async => LoyaltySummary.fromJson({
              'enabled': true,
              'balance': 1250,
              'completed_orders': 2,
              'can_spend': true,
              'config': const LoyaltyConfig().toJson(),
              'pending': <Object>[],
              'history': <Object>[],
            }),
          ),
          addressesProvider.overrideWith((ref) async => const []),
          myReturnsProvider.overrideWith((ref) async => const []),
          consoleSettingsProvider.overrideWith((ref) async => const ConsoleSettings()),
          supportWhatsappProvider.overrideWith((ref) async => '+22667402044'),
        ],
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Zongo Awa'), findsOneWidget);
    expect(find.text('Client fidèle'), findsOneWidget, reason: '4 commandes ≥ 2');
    expect(find.text('1\u00a0250'), findsWidgets);
    expect(find.text('Points · 12\u202f500 F'), findsOneWidget);
    expect(find.text('Espace équipe'), findsOneWidget);
    expect(find.text('Écrire à BurkiBuy'), findsOneWidget);
    // Une seule entrée par page ; réglages sortis de la roue (design mixte, 27/12/2026).
    for (final t in ['Favoris et alertes de prix', 'Mes points', 'Retours et échanges', 'Ouvrir ma boutique']) {
      expect(find.text(t), findsNothing, reason: '$t : déjà en compteur ou dans « Mes commandes »');
    }
    for (final t in [
      'Mes informations',
      'Mot de passe',
      'Notifications',
      'Animations et sons',
      'Conditions et confidentialité',
      'Supprimer mon compte',
      'Se déconnecter',
    ]) {
      expect(find.text(t), findsOneWidget, reason: t);
    }
    expect(find.byKey(const ValueKey('account-settings')), findsNothing, reason: 'plus de roue');
    expect(find.byKey(const ValueKey('cart-button')), findsOneWidget);
    expect(find.byKey(const ValueKey('counter-addresses')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('stage-shortcut-delivery')));
    await tester.pump();
    expect((stage, openedOrders), ('delivery', 1));
    await tester.ensureVisible(find.text('Animations et sons'));
    await tester.tap(find.text('Animations et sons'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('fx-sounds')), findsOneWidget);
  });

  testWidgets('Compte invité (concept A) : en-tête vert sous l’heure, panier, groupes, fonctions verrouillées', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 1400);
    tester.view.devicePixelRatio = 1;
    tester.view.padding = const FakeViewPadding(top: 40);
    addTearDown(tester.view.reset);
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (_, _) => const Scaffold(body: GuestAccountTab()),
        ),
        GoRoute(path: '/inscription', builder: (_, _) => const Text('Écran inscription')),
      ],
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          currentUserIdProvider.overrideWithValue(null),
          supportWhatsappProvider.overrideWith((ref) async => null),
        ],
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(find.text('Bienvenue')).dy, greaterThan(40), reason: 'pas sous la barre d’état');
    expect(find.byKey(const ValueKey('cart-button')), findsOneWidget);
    for (final t in ['Retrouver ma commande', 'Centre d’aide et FAQ', 'Conditions et confidentialité', 'Mes avis']) {
      expect(find.text(t), findsOneWidget, reason: t);
    }
    expect(find.text('Notifications'), findsNothing, reason: 'pas encore de session invitée');
    await tester.tap(find.byKey(const ValueKey('guest-create-account')));
    await tester.pumpAndSettle();
    expect(find.text('Écran inscription'), findsOneWidget);
  });

  test('étapes : à payer, à noter', () {
    expect(orderToPay(_o('a', 'approved')), isTrue);
    expect(orderToPay(_o('b', 'cancelled')), isFalse);
    expect(orderToPay(_o('c', 'delivered', paid: 9000)), isFalse);
    expect(orderToReview(_o('d', 'delivered', paid: 9000)), isTrue);
    expect(orderToReview(_o('e', 'delivered', paid: 9000, reviewed: true)), isFalse);
  });

  testWidgets('Animations et sons : chaque interrupteur est mémorisé sur le téléphone', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final container = ProviderContainer();
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: FeedbackSettingsPage()),
      ),
    );
    await tester.pumpAndSettle();
    expect(container.read(feedbackPrefsProvider).sounds, isTrue);
    await tester.tap(find.byKey(const ValueKey('fx-sounds')));
    await tester.pumpAndSettle();
    expect(container.read(feedbackPrefsProvider).sounds, isFalse);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getBool('fx.sounds'), isFalse);
  });
}
