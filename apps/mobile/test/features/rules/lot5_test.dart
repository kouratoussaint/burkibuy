import 'package:burkibuy/core/rules/app_rules.dart';
import 'package:burkibuy/core/rules/service_calendar.dart';
import 'package:burkibuy/core/rules/text_size.dart';
import 'package:burkibuy/core/supabase/providers.dart';
import 'package:burkibuy/design_system/components/mm_toast.dart';
import 'package:burkibuy/features/admin/data/rules_repository.dart';
import 'package:burkibuy/features/admin/domain/opening_page.dart';
import 'package:burkibuy/features/admin/presentation/admin_rules_pages.dart';
import 'package:burkibuy/features/admin/presentation/team_settings_page.dart';
import 'package:burkibuy/features/cart/data/cart_rules.dart';
import 'package:burkibuy/features/catalog/domain/shop_models.dart' show arrivalDay, estimatedArrival;
import 'package:burkibuy/features/home/presentation/app_gate.dart';
import 'package:burkibuy/features/home/presentation/notice_strip.dart';
import 'package:burkibuy/features/orders/presentation/order_detail_page.dart' show supportWhatsappProvider;
import 'package:burkibuy/features/profile/presentation/preferences_pages.dart';
import 'package:burkibuy/features/profile/presentation/widgets/profile_fields.dart';
import 'package:burkibuy/features/shops/shops.dart' show myShopProvider;
import 'package:burkibuy/features/stats/data/stats.dart';
import 'package:burkibuy/features/stats/presentation/gender_cards.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Rules extends Mock implements RulesRepository {}

const _week = {
  '1': ['08:00', '19:00'],
  '2': ['08:00', '19:00'],
  '6': ['08:00', '17:00'],
};
final _saturday = DateTime(2027, 1, 9, 16);

void main() {
  late _Rules rules;
  setUp(() {
    rules = _Rules();
    SharedPreferences.setMockInitialValues({});
    when(() => rules.save(any())).thenAnswer((_) async {});
  });
  tearDown(() {
    MmToast.hide();
    ServiceCalendar.current = const ServiceCalendar();
  });

  Future<void> pump(WidgetTester tester, Widget page, {List<Override> overrides = const []}) async {
    tester.view.physicalSize = const Size(1080, 5200);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          rulesRepositoryProvider.overrideWithValue(rules),
          myPermissionsProvider.overrideWith(
            (ref) async => {'settings.manage', 'shops.commission', 'orders.read', 'orders.manage', 'payments.record'},
          ),
          currentUserIdProvider.overrideWithValue('u1'),
          ...overrides,
        ],
        child: MaterialApp.router(
          routerConfig: GoRouter(
            initialLocation: '/page',
            routes: [
              GoRoute(
                path: '/',
                builder: (_, _) => const Scaffold(body: Text('accueil')),
              ),
              GoRoute(path: '/page', builder: (_, _) => page),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  group('Règles', () {
    test('heures de service : samedi 16 h + 6 h donne lundi 13 h, comme le serveur', () {
      expect(const ServiceCalendar().arrival(_saturday, 6), DateTime(2027, 1, 9, 22));
      final week = ServiceCalendar.fromJson(_week, null);
      expect(week.arrival(_saturday, 6), DateTime(2027, 1, 11, 13));
      final off = ServiceCalendar.fromJson(_week, [
        {'date': '2027-01-11', 'name': 'Férié'},
      ]);
      expect(off.arrival(_saturday, 6), DateTime(2027, 1, 12, 13));
      ServiceCalendar.current = week;
      expect(arrivalDay(6, _saturday), 'En 2 jours');
      expect(estimatedArrival('Bobo', const {'Bobo': 6}, 24, now: _saturday), DateTime(2027, 1, 11, 13));
    });
    test('livraison offerte, minimum et partage de la remise', () {
      final r = CartRules.fromJson({
        'min_shop': 2000,
        'free_min': 25000,
        'free_cities': ['Ouagadougou'],
      });
      expect(r.missingMin(1500), 500);
      expect(r.missingFree('ouagadougou', 12500), 12500);
      expect(r.missingFree('Ouagadougou', 25000), 0);
      expect(r.missingFree('Koudougou', 90000), isNull);
      expect(r.missingFree(null, 90000), isNull);
      expect(const CartRules(freeMin: 5000).missingFree(null, 6000), 0);
      expect(const CartRules().missingFree('Ouagadougou', 90000), isNull);
      expect(shareDiscount([10000, 10000, 10000], 1000), [333, 333, 334]);
      expect(shareDiscount([10000, 5000], 1000, only: 1), [0, 1000]);
    });
    test('bandeau entre ses deux dates', () {
      final n = AppNotice.fromJson({
        'on': true,
        'text': ' Fêtes ',
        'from': '2027-01-09T08:00:00Z',
        'to': '2027-01-10T08:00:00Z',
        'color': 'inconnue',
      });
      expect(n.text, 'Fêtes');
      expect(n.color, 'yellow');
      expect(n.isLive(DateTime.utc(2027, 1, 9, 12)), isTrue);
      expect(n.isLive(DateTime.utc(2027, 1, 10, 9)), isFalse);
      expect(const AppNotice(text: 'x').isLive(DateTime(2027)), isFalse);
    });
    test('page d’ouverture : gardée par compte', () async {
      await OpeningMemory.save('u1', OpeningPage.proofs);
      final prefs = await SharedPreferences.getInstance();
      expect(OpeningMemory.routesFor(prefs, 'u1'), ['/admin', '/admin/captures']);
      expect(OpeningMemory.routesFor(prefs, 'u2'), isEmpty);
      expect(OpeningMemory.routesFor(prefs, null), isEmpty);
    });
  });

  group('Client', () {
    testWidgets('maintenance : le client voit la page, l’équipe et la boutique du vendeur restent ouvertes', (
      tester,
    ) async {
      Future<void> gate(String at, Set<String> perms) async {
        final router = GoRouter(
          initialLocation: at,
          routes: [
            for (final p in ['/accueil', '/ma-boutique'])
              GoRoute(
                path: p,
                builder: (_, _) => Scaffold(body: Text('page $p')),
              ),
          ],
        );
        await tester.pumpWidget(
          ProviderScope(
            key: UniqueKey(),
            overrides: [
              appRulesProvider.overrideWith(
                (ref) async => AppRules(
                  maintenance: Maintenance(on: true, message: 'Travaux', until: DateTime(2026, 12, 31, 6)),
                ),
              ),
              myPermissionsProvider.overrideWith((ref) async => perms),
              myShopProvider.overrideWith((ref) async => null),
              isGuestProvider.overrideWithValue(false),
              supportWhatsappProvider.overrideWith((ref) async => '+22665258201'),
            ],
            child: MaterialApp.router(
              routerConfig: router,
              builder: (_, child) => AppGate(router: router, child: child!),
            ),
          ),
        );
        await tester.pumpAndSettle();
      }

      await gate('/accueil', const {});
      expect(find.byKey(const ValueKey('maintenance')), findsOneWidget);
      expect(find.text('Travaux'), findsOneWidget);
      expect(find.text('31/12/2026 à 06:00'), findsOneWidget);
      expect(find.text('Écrire à BurkiBuy'), findsOneWidget);
      await gate('/accueil', const {'orders.read'});
      expect(find.byKey(const ValueKey('maintenance')), findsNothing);
      await gate('/ma-boutique', const {});
      expect(find.byKey(const ValueKey('maintenance')), findsNothing);
    });

    testWidgets('bandeau : s’ouvre et se ferme', (tester) async {
      String? opened;
      await pump(
        tester,
        Scaffold(body: NoticeStrip(onOpen: (l) => opened = l)),
        overrides: [
          appRulesProvider.overrideWith(
            (ref) async => const AppRules(
              notice: AppNotice(on: true, text: 'Bonnes fêtes', link: 'promo'),
            ),
          ),
        ],
      );
      await tester.tap(find.text('Bonnes fêtes'));
      expect(opened, 'promo');
      await tester.tap(find.byTooltip('Fermer le message'));
      await tester.pump();
      expect(find.text('Bonnes fêtes'), findsNothing);
    });

    testWidgets('taille du texte : choix gardé, puis réglage du téléphone', (tester) async {
      await pump(tester, const TextSizeScope(child: TextSizePage()));
      double scale() => MediaQuery.textScalerOf(tester.element(find.text('12 500 F'))).scale(10);
      expect(scale(), 10);
      await tester.tap(find.byKey(const ValueKey('text-huge')));
      await tester.pumpAndSettle();
      expect(scale(), 13);
      expect((await SharedPreferences.getInstance()).getString('ui.text_size'), 'huge');
      await tester.tap(find.byKey(const ValueKey('text-phone')));
      await tester.pumpAndSettle();
      expect(scale(), 10);
    });

    testWidgets('sexe : facultatif, trois choix', (tester) async {
      String? v = 'female';
      await pump(
        tester,
        Scaffold(
          body: StatefulBuilder(
            builder: (_, set) => GenderField(value: v, onChanged: (x) => set(() => v = x)),
          ),
        ),
      );
      await tester.tap(find.byKey(const ValueKey('gender-male')));
      expect(v, 'male');
      await tester.tap(find.byKey(const ValueKey('gender-none')));
      expect(v, isNull);
      expect(find.textContaining('jamais montré aux vendeurs'), findsOneWidget);
    });
  });

  group('Équipe et console', () {
    testWidgets('mes réglages : page d’ouverture et alertes du rôle', (tester) async {
      Map<String, dynamic> json(String opening, {bool proof = true}) => {
        'opening': opening,
        'roles': ['Gérant(e)'],
        'alerts': [
          {'key': 'proof', 'label': 'Capture à vérifier', 'on': proof},
        ],
        'digest': {'hour': 19, 'on': true},
      };
      when(() => rules.mySettings()).thenAnswer((_) async => TeamSettings.fromJson(json('client')));
      when(() => rules.setMySettings({'opening': 'orders'}))
          .thenAnswer((_) async => TeamSettings.fromJson(json('orders')));
      when(() => rules.setMySettings({'proof': false}))
          .thenAnswer((_) async => TeamSettings.fromJson(json('orders', proof: false)));
      await pump(tester, const TeamSettingsPage());
      expect(find.text('Gérant(e)'), findsOneWidget);
      expect(find.text('À 19 h'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('open-orders')));
      await tester.pumpAndSettle();
      final prefs = await SharedPreferences.getInstance();
      expect(OpeningMemory.routesFor(prefs, 'u1'), ['/admin', '/admin/commandes']);
      await tester.tap(find.byKey(const ValueKey('alert-proof')));
      await tester.pumpAndSettle();
      verify(() => rules.setMySettings({'proof': false})).called(1);
    });

    testWidgets('livraison offerte : tout part en une fois', (tester) async {
      when(() => rules.settings()).thenAnswer(
        (_) async => {
          'address.cities': ['Ouagadougou', 'Bobo-Dioulasso'],
          'delivery.free_enabled': false,
          'delivery.free_min': 25000,
          'delivery.service_hours': _week,
          'delivery.holidays': [
            {'date': '2027-01-01', 'name': 'Nouvel An'},
          ],
        },
      );
      await pump(tester, const AdminDeliveryRulesPage());
      expect(find.text('8 h à 19 h'), findsOneWidget);
      expect(find.text('8 h à 17 h'), findsOneWidget);
      expect(find.text('Pas de livraison'), findsOneWidget);
      expect(find.text('1 jour prévu'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('free-on')));
      await tester.tap(find.text('La boutique'));
      await tester.enterText(find.byKey(const ValueKey('min-shop')), '2 000');
      await tester.tap(find.byKey(const ValueKey('free-cities')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Ouagadougou'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Fermer'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Enregistrer'));
      await tester.pumpAndSettle();
      final sent = verify(() => rules.save(captureAny())).captured.single as Map<String, dynamic>;
      expect(sent['delivery.free_enabled'], true);
      expect(sent['delivery.free_payer'], 'shop');
      expect(sent['delivery.free_cities'], ['Ouagadougou']);
      expect(sent['orders.min_shop_amount'], 2000);
      expect((sent['delivery.service_hours'] as Map).keys, ['1', '2', '3', '4', '5', '6']);
    });

    testWidgets('maintenance : confirmée en tapant FERMER', (tester) async {
      when(() => rules.settings()).thenAnswer(
        (_) async => {
          'app.maintenance': {'on': false, 'message': 'Travaux'},
        },
      );
      when(() => rules.openCarts()).thenAnswer((_) async => 3);
      await pump(tester, const AdminNoticePage());
      await tester.tap(find.byKey(const ValueKey('maintenance-on')));
      await tester.pumpAndSettle();
      expect(find.text('3 clients ont un panier en cours. Il est gardé.'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('close-go')));
      await tester.pumpAndSettle();
      verifyNever(() => rules.save(any()));
      await tester.enterText(find.byKey(const ValueKey('close-word')), 'FERMER');
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('close-go')));
      await tester.pumpAndSettle();
      final sent = verify(() => rules.save(captureAny())).captured.single as Map<String, dynamic>;
      expect(sent['app.maintenance'], {'on': true, 'message': 'Travaux', 'until': null});
    });

    testWidgets('commission : un taux propre, un retour au taux général', (tester) async {
      when(() => rules.categoryRates()).thenAnswer(
        (_) async => (
          general: 5,
          canEdit: true,
          categories: const [
            (id: 'c1', name: 'Mode', products: 3, rate: null),
            (id: 'c2', name: 'Tech', products: 2, rate: 4),
          ],
        ),
      );
      when(
        () => rules.saveRates(
          general: any(named: 'general'),
          categories: any(named: 'categories'),
        ),
      ).thenAnswer((_) async {});
      await pump(tester, const AdminCommissionPage());
      expect(find.text('1 taux propre'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('own-c1')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const ValueKey('rate-c1')), '7,5');
      await tester.tap(find.byTooltip('Reprendre le taux général').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Enregistrer'));
      await tester.pumpAndSettle();
      verify(() => rules.saveRates(general: null, categories: {'c1': 7.5, 'c2': null})).called(1);
    });

    testWidgets('alertes : qui reçoit quoi', (tester) async {
      when(() => rules.settings()).thenAnswer(
        (_) async => {
          'team.alerts': {
            'proof': ['super_admin'],
          },
        },
      );
      await pump(tester, const AdminTeamAlertsPage());
      expect(find.text('Administrateur'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('alert-proof')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('role-caissier')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('alert-save')));
      await tester.pumpAndSettle();
      verify(
        () => rules.save({
          'team.alerts': {
            'proof': ['super_admin', 'caissier'],
          },
        }),
      ).called(1);
      expect(find.text('Administrateur, Caissier(ère)'), findsOneWidget);
    });

    testWidgets('statistiques par sexe : un petit groupe n’est pas détaillé', (tester) async {
      final g = GenderStats.fromJson({
        'buyers': 20,
        'min_group': 5,
        'groups': {
          'female': {'buyers': 12, 'hidden': false, 'basket_fcfa': 8840},
          'male': {'buyers': null, 'hidden': true},
          'unknown': {'buyers': 6, 'hidden': false},
        },
        'categories': [],
      });
      await pump(
        tester,
        Scaffold(
          body: SingleChildScrollView(child: GenderCards(g: g, finance: true)),
        ),
      );
      expect(find.textContaining('12 60 %', findRichText: true), findsOneWidget);
      expect(find.textContaining('Moins de 5', findRichText: true), findsOneWidget);
      expect(find.text('6 acheteurs n’ont rien précisé, 30 %.'), findsOneWidget);
      expect(find.text('Un groupe de moins de 5 personnes n’est pas détaillé.'), findsOneWidget);
    });
  });
}
