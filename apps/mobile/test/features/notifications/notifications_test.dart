import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:burkibuy/core/supabase/providers.dart';
import 'package:burkibuy/design_system/components/mm_toast.dart';
import 'package:burkibuy/features/notifications/data/notifications_repository.dart';
import 'package:burkibuy/features/notifications/presentation/admin_notifications_page.dart';
import 'package:burkibuy/features/notifications/presentation/notification_preferences_page.dart';
import 'package:burkibuy/features/notifications/presentation/notifications_page.dart';
import 'package:burkibuy/features/orders/data/orders_repository.dart';
import 'package:burkibuy/features/orders/presentation/checkout_page.dart' show ordersRepositoryProvider;

class _Repo extends Mock implements NotificationsRepository {}

class _Orders extends Mock implements OrdersRepository {}

final _now = DateTime(2026, 12, 15, 11);

AppNotification _n(String id, String code, String category, DateTime at, {bool read = false, String? route}) =>
    AppNotification(
      id: id,
      title: 'Titre $id',
      body: 'Message $id',
      category: category,
      templateCode: code,
      createdAt: at,
      readAt: read ? at : null,
      route: route,
    );

const _oid = '11111111-2222-4333-8444-555555555555';
var _list = [
  _n('a', 'order.approved', 'orders', _now.subtract(const Duration(minutes: 12)), route: '/commandes/o1'),
  _n('b', 'order.in_production', 'orders', _now.subtract(const Duration(hours: 2)), read: true),
  _n('c', 'team.customer.created', 'system', DateTime(2026, 12, 14, 17, 24)),
];

void main() {
  late _Repo repo;
  late _Orders orders;
  setUp(() {
    repo = _Repo();
    orders = _Orders();
    when(() => orders.confirmReceived(any())).thenAnswer((_) async {});
    when(() => repo.markRead(any())).thenAnswer((_) async {});
    when(repo.markRead).thenAnswer((_) async {});
  });
  tearDown(MmToast.hide);

  test('heure relative (maquette ADM-14)', () {
    expect(relativeTime(_now.subtract(const Duration(minutes: 12)), _now), 'Il y a 12 min');
    expect(relativeTime(_now.subtract(const Duration(hours: 1)), _now), 'Il y a 1 h');
    expect(relativeTime(DateTime(2026, 12, 14, 17, 24), _now), 'Hier à 17:24');
    expect(relativeTime(DateTime(2026, 12, 2, 9, 5), _now), '02/12/2026 à 09:05');
  });

  Future<void> pump(WidgetTester tester, Widget home, {Set<String> perms = const {}}) async {
    tester.view.physicalSize = const Size(1080, 3000);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    final router = GoRouter(
      initialLocation: '/test',
      routes: [
        GoRoute(path: '/test', builder: (_, _) => home),
        GoRoute(
          path: NotificationsPage.route,
          builder: (_, _) => NotificationsPage(now: () => _now),
        ),
        GoRoute(path: '/commandes/:id', builder: (_, s) => Text('Suivi ${s.pathParameters['id']}')),
        GoRoute(path: AdminNotificationsPage.route, builder: (_, _) => const Text('Réglages')),
      ],
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          notificationsRepositoryProvider.overrideWithValue(repo),
          ordersRepositoryProvider.overrideWithValue(orders),
          notificationsProvider.overrideWith((ref) => Stream.value(_list)),
          myPermissionsProvider.overrideWith((ref) async => perms),
        ],
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('rappel « J’ai bien reçu » : confirmation depuis la notification, « Un problème » ouvre la commande', (
    tester,
  ) async {
    final before = _list;
    addTearDown(() => _list = before);
    _list = [
      _n('r', 'order.receipt_reminder', 'orders', _now.subtract(const Duration(minutes: 5)), route: '/commandes/$_oid'),
      _n('s', 'order.receipt_reminder', 'orders', _now.subtract(const Duration(minutes: 6)), route: '/commandes/o2'),
    ];
    expect(receiptOrderId('/commandes/$_oid'), _oid);
    expect(receiptOrderId('/commandes/o2'), isNull);
    await pump(tester, NotificationsPage(now: () => _now));
    expect(find.byKey(const ValueKey('receipt-ok-$_oid')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('receipt-ok-$_oid')));
    await tester.pumpAndSettle();
    verify(() => orders.confirmReceived(_oid)).called(1);
    verify(() => repo.markRead(['r'])).called(1);
    expect(find.text('Réception confirmée.'), findsOneWidget);
    expect(find.byKey(const ValueKey('receipt-problem-$_oid')), findsNothing, reason: 'confirmée : plus de boutons');
  });

  testWidgets('rappel « J’ai bien reçu » : « Un problème » ouvre la commande', (tester) async {
    final before = _list;
    addTearDown(() => _list = before);
    _list = [_n('r', 'order.receipt_reminder', 'orders', _now, route: '/commandes/$_oid')];
    await pump(tester, NotificationsPage(now: () => _now));
    await tester.tap(find.byKey(const ValueKey('receipt-problem-$_oid')));
    await tester.pumpAndSettle();
    expect(find.text('Suivi $_oid'), findsOneWidget);
    verifyNever(() => orders.confirmReceived(any()));
  });

  testWidgets('cloche : nombre de non lues', (tester) async {
    await pump(tester, const Scaffold(body: NotificationBell()));
    expect(find.text('2'), findsOneWidget);
    expect(find.byTooltip('Notifications, 2 non lues'), findsOneWidget);
    await tester.tap(find.byType(NotificationBell));
    await tester.pumpAndSettle();
    expect(find.text('Notifications'), findsOneWidget);
  });

  testWidgets('liste : groupes par jour, point non lu, onglets, ouverture du suivi', (tester) async {
    await pump(tester, NotificationsPage(now: () => _now));
    expect(find.text('Aujourd’hui'), findsOneWidget);
    expect(find.text('Hier'), findsOneWidget);
    expect(find.byKey(const ValueKey('unread-a')), findsOneWidget);
    expect(find.byKey(const ValueKey('unread-b')), findsNothing);
    expect(find.text('Il y a 12 min'), findsOneWidget);
    expect(find.byTooltip('Canaux et modèles'), findsNothing, reason: 'sans notifications.manage');

    await tester.ensureVisible(find.text('Compte'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Compte'));
    await tester.pumpAndSettle();
    expect(find.text('Titre a'), findsNothing);
    expect(find.text('Titre c'), findsOneWidget);
    await tester.ensureVisible(find.text('Toutes'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Toutes'));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Tout marquer comme lu'));
    await tester.pumpAndSettle();
    verify(repo.markRead).called(1);

    await tester.tap(find.text('Titre a'));
    await tester.pumpAndSettle();
    verify(() => repo.markRead(['a'])).called(1);
    expect(find.text('Suivi o1'), findsOneWidget);
  });

  testWidgets('équipe : accès aux canaux et modèles', (tester) async {
    await pump(tester, NotificationsPage(now: () => _now), perms: {'notifications.manage'});
    await tester.tap(find.byTooltip('Canaux et modèles'));
    await tester.pumpAndSettle();
    expect(find.text('Réglages'), findsOneWidget);
  });

  group('administration', () {
    const template = NotificationTemplate(
      code: 'order.ready',
      category: 'orders',
      audience: 'client',
      title: 'Commande prête',
      body: 'La commande {{numero}} est prête.',
      pushBody: 'Votre commande est prête.',
      active: true,
      description: 'Client : fabrication terminée',
    );

    Future<void> pumpAdmin(WidgetTester tester) async {
      when(repo.templates).thenAnswer((_) async => [template]);
      when(repo.channels).thenAnswer((_) async => {'push': false, 'whatsapp': false, 'sms': false, 'email': false});
      when(() => repo.setChannels(any())).thenAnswer((_) async {});
      when(
        () => repo.updateTemplate(
          any(),
          title: any(named: 'title'),
          body: any(named: 'body'),
          pushBody: any(named: 'pushBody'),
          active: any(named: 'active'),
        ),
      ).thenAnswer((_) async {});
      tester.view.physicalSize = const Size(1080, 4400);
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            notificationsRepositoryProvider.overrideWithValue(repo),
            myPermissionsProvider.overrideWith((ref) async => {'notifications.manage'}),
          ],
          child: const MaterialApp(home: AdminNotificationsPage()),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('canal activé : file d’envoi en attente de son fournisseur', (tester) async {
      await pumpAdmin(tester);
      expect(find.text('Fournisseur WhatsApp Business à choisir'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('channel-whatsapp')));
      await tester.pumpAndSettle();
      verify(() => repo.setChannels({'push': false, 'whatsapp': true, 'sms': false, 'email': false})).called(1);
    });

    testWidgets('modèle modifié et désactivé', (tester) async {
      await pumpAdmin(tester);
      await tester.tap(find.text('Commande prête'));
      await tester.pumpAndSettle();
      await tester.enterText(find.widgetWithText(TextField, 'La commande {{numero}} est prête.'), 'Prête : {{numero}}');
      await tester.tap(find.text('Modèle actif'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Enregistrer'));
      await tester.pumpAndSettle();
      verify(
        () => repo.updateTemplate(
          'order.ready',
          title: 'Commande prête',
          body: 'Prête : {{numero}}',
          pushBody: 'Votre commande est prête.',
          active: false,
        ),
      ).called(1);
    });
  });

  testWidgets('préférences : couper le push, erreur annulée', (tester) async {
    final r = _Repo();
    when(r.preferences).thenAnswer((_) async => const NotificationPreferences());
    when(() => r.setPreferences({'push': false})).thenAnswer((_) async => const NotificationPreferences(push: false));
    when(() => r.setPreferences({'promotions': false})).thenThrow(Exception('réseau'));
    tester.view.physicalSize = const Size(1080, 3000);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [notificationsRepositoryProvider.overrideWithValue(r)],
        child: const MaterialApp(home: NotificationPreferencesPage()),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.widget<SwitchListTile>(find.byKey(const ValueKey('pref-push'))).value, isTrue);
    await tester.tap(find.byKey(const ValueKey('pref-push')));
    await tester.pumpAndSettle();
    verify(() => r.setPreferences({'push': false})).called(1);
    expect(tester.widget<SwitchListTile>(find.byKey(const ValueKey('pref-push'))).value, isFalse);
    await tester.tap(find.byKey(const ValueKey('pref-promotions')));
    await tester.pumpAndSettle();
    expect(
      tester.widget<SwitchListTile>(find.byKey(const ValueKey('pref-promotions'))).value,
      isTrue,
      reason: 'retour à l\'état enregistré',
    );
    MmToast.hide();
  });

  testWidgets('préférences : e-mails (D96) avec l’adresse, promotions coupées par défaut', (tester) async {
    final r = _Repo();
    when(r.preferences)
        .thenAnswer((_) async => const NotificationPreferences(email: 'awa@test.bf', emailSource: 'compte'));
    when(() => r.setPreferences({'email_promotions': true}))
        .thenAnswer((_) async => const NotificationPreferences(email: 'awa@test.bf', emailPromotions: true));
    tester.view.physicalSize = const Size(1080, 3000);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [notificationsRepositoryProvider.overrideWithValue(r)],
        child: const MaterialApp(home: NotificationPreferencesPage()),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('awa@test.bf'), findsOneWidget);
    expect(tester.widget<SwitchListTile>(find.byKey(const ValueKey('pref-email_orders'))).value, isTrue);
    expect(tester.widget<SwitchListTile>(find.byKey(const ValueKey('pref-email_promotions'))).value, isFalse);
    await tester.tap(find.byKey(const ValueKey('pref-email_promotions')));
    await tester.pumpAndSettle();
    verify(() => r.setPreferences({'email_promotions': true})).called(1);
    expect(tester.widget<SwitchListTile>(find.byKey(const ValueKey('pref-email_promotions'))).value, isTrue);
  });

  testWidgets('préférences : sans adresse, pas de ligne e-mail', (tester) async {
    final r = _Repo();
    when(r.preferences).thenAnswer((_) async => const NotificationPreferences());
    await tester.pumpWidget(
      ProviderScope(
        overrides: [notificationsRepositoryProvider.overrideWithValue(r)],
        child: const MaterialApp(home: NotificationPreferencesPage()),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('pref-email')), findsNothing);
  });
}
