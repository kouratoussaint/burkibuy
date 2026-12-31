import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:burkibuy/core/feedback/feedback.dart';
import 'package:burkibuy/core/supabase/providers.dart';
import 'package:burkibuy/features/admin/data/console_repository.dart';
import 'package:burkibuy/features/catalog/presentation/shop/shop_providers.dart';
import 'package:burkibuy/features/loyalty/data/loyalty_repository.dart';
import 'package:burkibuy/features/orders/data/orders_repository.dart';
import 'package:burkibuy/features/orders/presentation/checkout_page.dart' show myOrdersProvider;
import 'package:burkibuy/features/orders/presentation/my_orders_section.dart';
import 'package:burkibuy/features/orders/presentation/order_detail_page.dart' show supportWhatsappProvider;
import 'package:burkibuy/features/returns/returns.dart' show myReturnsProvider;
import 'package:burkibuy/features/notifications/data/notifications_repository.dart' show NotificationPreferences;
import 'package:burkibuy/features/notifications/presentation/notification_preferences_page.dart';
import 'package:burkibuy/features/profile/data/profile_repository.dart';
import 'package:burkibuy/features/profile/presentation/account_team.dart';
import 'package:burkibuy/features/profile/presentation/widgets/account_rows.dart';
import 'package:burkibuy/features/shops/seller_orders.dart' show sellerOrdersProvider;
import 'package:burkibuy/features/shops/shops.dart';
import 'package:burkibuy/features/profile/presentation/account_tab.dart';
import 'package:burkibuy/features/profile/presentation/profile_providers.dart';

class _Fav extends FavoritesNotifier {
  @override
  Future<Set<String>> build() async => {'p1', 'p2', 'p3'};
}

class _Prefs extends ShoppingPreferencesNotifier {
  @override
  Future<ShoppingPreferences> build() async => (payment: 'orange_money', city: null);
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
  /// Compte affiché avec ces droits ; les fournisseurs du réseau sont remplacés.
  Future<List<String>> pumpAccount(
    WidgetTester tester, {
    Set<String> perms = const {},
    List<String> roles = const [],
    Map<String, dynamic> overview = const {},
    MyShop? shop,
    double width = 415,
  }) async {
    tester.view.physicalSize = Size(width, 1700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final seen = <String>[];
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (_, _) => Scaffold(
            body: Consumer(
              builder: (context, ref, _) {
                ref.listen(orderStageRequestProvider, (_, s) => seen.add('étape $s'));
                return AccountTab(onOpenOrders: () => seen.add('commandes'));
              },
            ),
          ),
        ),
      ],
      errorBuilder: (_, s) {
        seen.add(s.uri.toString());
        return const Scaffold();
      },
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          currentUserEmailProvider.overrideWith((ref) => 'awa@test.bf'),
          myPermissionsProvider.overrideWith((ref) async => perms),
          consoleOverviewProvider.overrideWith((ref) async => ConsoleOverview.fromJson(overview)),
          consoleHeaderProvider.overrideWith(
            (ref) async => (
              name: null,
              roles: roles,
              returnsOpen: 1,
              reportsOpen: null,
              badgesPending: null,
              brandsPending: null,
              payoutsPending: null,
            ),
          ),
          myShopProvider.overrideWith((ref) async => shop),
          sellerOrdersProvider.overrideWith((ref) async => throw Exception('hors sujet')),
          shoppingPreferencesProvider.overrideWith(_Prefs.new),
          notificationPreferencesProvider.overrideWith(
            (ref) async => const NotificationPreferences(promotions: false, points: false),
          ),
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
          supportWhatsappProvider.overrideWith((ref) async => '+22667402044'),
        ],
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await tester.pumpAndSettle();
    return seen;
  }

  int countOf(WidgetTester tester, String key) => tester.widget<AccountRow>(find.byKey(ValueKey(key))).count;
  double top(WidgetTester tester, String text) => tester.getTopLeft(find.text(text)).dy;

  testWidgets('Compte d’un client (CB-1) : une entrée par page, valeurs utiles, commandes par étape', (tester) async {
    final seen = await pumpAccount(tester);
    expect(find.text('Zongo Awa'), findsOneWidget);
    expect(find.text('+226 70 00 00 01'), findsOneWidget);
    expect(find.text('1\u202f250, soit 12\u202f500 F'), findsOneWidget);
    expect(find.text('5 sur 7'), findsOneWidget, reason: 'deux notifications coupées');
    expect(find.text('Orange Money'), findsOneWidget);
    for (final t in [
      'Retours et échanges',
      'Favoris',
      'Mes points',
      'Mes adresses',
      'Mes informations',
      'Mot de passe',
      'Mes préférences',
      'Notifications',
      'Taille du texte',
      'Animations et sons',
      'Questions fréquentes',
      'Revoir le guide',
      'Écrire à BurkiBuy',
      'Conditions et confidentialité',
      'Se déconnecter',
      'Supprimer mon compte',
    ]) {
      expect(find.text(t), findsOneWidget, reason: t);
    }
    expect(find.text('Console d’administration'), findsNothing);
    expect(find.text('Ma boutique'), findsNothing);
    expect(find.byKey(const ValueKey('cart-button')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('stage-shortcut-delivery')));
    await tester.pump();
    expect(seen, ['étape delivery', 'commandes']);
  });

  testWidgets('se déconnecter demande confirmation ; « Rester connecté » ne fait rien', (tester) async {
    await pumpAccount(tester);
    await tester.tap(find.byKey(const ValueKey('account-sign-out')));
    await tester.pumpAndSettle();
    expect(find.text('Se déconnecter ?'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('sign-out-cancel')));
    await tester.pumpAndSettle();
    expect(find.text('Se déconnecter ?'), findsNothing);
    expect(find.text('Zongo Awa'), findsOneWidget);
  });

  testWidgets('administrateur avec boutique (CB-3) : les deux espaces, total à traiter', (tester) async {
    await pumpAccount(
      tester,
      width: 340,
      perms: {'users.manage', 'orders.manage', 'orders.read', 'payments.record', 'shops.payouts'},
      roles: ['Administrateur'],
      overview: {'to_confirm': 2, 'sellers_to_confirm': 1, 'proofs': 4},
      shop: MyShop(
        id: 's1',
        name: 'FS SHOP',
        type: SellerType.values.first,
        city: 'Bobo-Dioulasso',
        status: 'active',
        createdAt: DateTime(2026, 12, 26),
      ),
    );
    expect(find.text('Équipe BurkiBuy, administrateur'), findsOneWidget);
    expect(countOf(tester, 'account-staff'), 8, reason: '3 commandes, 4 captures, 1 retour');
    expect(find.byKey(const ValueKey('team-orders')), findsNothing);
    expect(top(tester, 'Ma boutique'), lessThan(top(tester, 'Console d’administration')));
    expect(top(tester, 'Console d’administration'), lessThan(top(tester, 'Mes commandes')));
    expect(tester.takeException(), isNull);
  });

  testWidgets('livreur (CB-6) : ses livraisons d’abord, puis la console', (tester) async {
    final seen = await pumpAccount(
      tester,
      perms: {'orders.read', 'deliveries.manage', 'payments.record'},
      roles: ['Livreur'],
      overview: {'my_deliveries': 3, 'proofs': 9},
    );
    expect(countOf(tester, 'team-deliveries'), 3);
    expect(countOf(tester, 'account-staff'), 0);
    expect(find.byKey(const ValueKey('team-proofs')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('team-deliveries')));
    await tester.pumpAndSettle();
    expect(seen.last, '/admin/livraisons');
  });

  test('raccourcis selon les droits', () {
    expect(teamShortcutsFor({'orders.manage', 'deliveries.manage', 'payments.record'}), [TeamShortcut.orders]);
    expect(teamShortcutsFor({'orders.read', 'payments.record'}), [TeamShortcut.proofs]);
    expect(teamShortcutsFor({'orders.read', 'payments.record', 'shops.payouts'}), [
      TeamShortcut.proofs,
      TeamShortcut.payouts,
    ]);
    expect(teamShortcutsFor({'users.manage', 'orders.manage'}), isEmpty);
    expect(teamShortcutsFor({'production.read'}), isEmpty);
  });

  testWidgets('administrateur sans boutique : « Ma boutique » est la boutique officielle ; pas pour un autre rôle', (
    tester,
  ) async {
    await pumpAccount(tester, perms: {'users.manage', 'shops.read'}, roles: ['Administrateur']);
    expect(find.byKey(const ValueKey('account-official-shop')), findsOneWidget);
    expect(find.text('Ma boutique'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await pumpAccount(tester, perms: {'orders.manage'}, roles: ['Gestionnaire']);
    expect(find.text('Ma boutique'), findsNothing);
  });

  testWidgets('Compte d’un visiteur (CB-7) : créer un compte, retrouver sa commande', (tester) async {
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
    for (final t in ['Retrouver ma commande', 'Taille du texte', 'Questions fréquentes', 'Se connecter']) {
      expect(find.text(t), findsOneWidget, reason: t);
    }
    expect(find.text('Notifications'), findsNothing, reason: 'pas encore de session invitée');
    expect(find.text('Se déconnecter'), findsNothing);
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
