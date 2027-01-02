import 'package:burkibuy/core/supabase/providers.dart';
import 'package:burkibuy/features/admin/data/rules_repository.dart';
import 'package:burkibuy/features/offers/admin_offers_pages.dart';
import 'package:burkibuy/features/offers/offers.dart';
import 'package:burkibuy/features/offers/offers_pages.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';

class _Repo extends Mock implements OffersRepository {}

class _Rules extends Mock implements RulesRepository {}

final _mine = MyOffers.fromJson(const {
  'vouchers': [
    {'code': 'BV1234567890', 'amount': 1000, 'min': 10000, 'ends_at': '2027-01-09T23:59:00Z', 'origin': 'welcome'},
  ],
  'referral': {
    'code': 'ERIC4821',
    'referrer': 1500,
    'referred': 500,
    'min': 10000,
    'joined': 2,
    'rewarded': 1,
    'can_enter': true,
    'entered': false,
  },
  'visits': {'points': 1, 'monthly': 30, 'month': 12},
});

void main() {
  late _Repo repo;
  setUp(() {
    repo = _Repo();
    when(() => repo.season()).thenAnswer((_) async => null);
    when(() => repo.results(any())).thenAnswer((_) async => OffersResults.fromJson(const {}));
  });
  setUpAll(() => registerFallbackValue(SeasonSale(name: 'x', startsAt: DateTime(2027), endsAt: DateTime(2027, 2))));

  Future<void> pump(WidgetTester tester, Widget page, {_Rules? rules}) async {
    tester.view
      ..physicalSize = const Size(390, 1900)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          offersRepositoryProvider.overrideWithValue(repo),
          if (rules != null) rulesRepositoryProvider.overrideWithValue(rules),
          isGuestProvider.overrideWithValue(false),
          currentUserIdProvider.overrideWithValue('u1'),
          myPermissionsProvider.overrideWith((ref) async => {'settings.manage', 'catalog.manage'}),
        ],
        child: MaterialApp(home: page),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('bons, parrainage, points ; code inconnu puis accepté', (tester) async {
    when(() => repo.mine()).thenAnswer((_) async => _mine);
    when(() => repo.useReferral('FAUX')).thenAnswer((_) async => false);
    when(() => repo.useReferral('AWA1234')).thenAnswer((_) async => true);
    await pump(tester, const OffersPage());
    expect(find.textContaining('offerts'), findsOneWidget);
    expect(find.text('ERIC4821'), findsOneWidget);
    expect(find.text('12 sur 30 ce mois-ci'), findsOneWidget);
    expect(find.text('2 inscrits, 1 récompensé'), findsOneWidget);
    await tester.enterText(find.byKey(const ValueKey('referral-enter')), 'FAUX');
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('referral-save')));
    await tester.pumpAndSettle();
    expect(find.textContaining('Code inconnu'), findsOneWidget);
    await tester.enterText(find.byKey(const ValueKey('referral-enter')), 'AWA1234');
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('referral-save')));
    await tester.pumpAndSettle();
    verify(() => repo.useReferral('AWA1234')).called(1);
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('accueil : rien sans offre ; vente et bon sinon', (tester) async {
    when(() => repo.mine()).thenAnswer((_) async => const MyOffers());
    await pump(tester, const Scaffold(body: HomeOffers()));
    expect(find.byType(Icon), findsNothing);
    when(() => repo.mine()).thenAnswer((_) async => _mine);
    when(() => repo.season()).thenAnswer(
      (_) async => (
        id: 's1',
        name: 'Vente de Noël',
        message: 'Cadeaux',
        endsAt: DateTime(2027, 12, 25, 23, 59),
        count: 3,
        products: const <String>[],
      ),
    );
    await pump(tester, const Scaffold(body: HomeOffers(key: ValueKey('2'))));
    ProviderScope.containerOf(tester.element(find.byType(HomeOffers)))
      ..invalidate(myOffersProvider)
      ..invalidate(seasonNowProvider);
    await tester.pumpAndSettle();
    expect(find.text('Vente de Noël'), findsOneWidget);
    expect(find.byKey(const ValueKey('home-voucher')), findsOneWidget);
  });

  testWidgets('console : ouvrir le bon de bienvenue', (tester) async {
    final rules = _Rules();
    when(rules.settings).thenAnswer(
      (_) async => {
        'offers.welcome': {'on': false, 'amount': 1000, 'min': 10000, 'days': 7},
        'offers.referral': {'on': false, 'referrer': 1000, 'referred': 1000, 'min': 10000, 'days': 30, 'monthly': 10},
        'offers.visits': {'on': false, 'points': 1, 'monthly': 30},
        'offers.cart': {'on': true, 'hours': 24},
      },
    );
    when(() => rules.save(any())).thenAnswer((_) async {});
    await pump(tester, const AdminOffersPage(), rules: rules);
    expect(find.textContaining('La fidélité est fermée'), findsOneWidget);
    await tester.tap(find.descendant(of: find.byKey(const ValueKey('offers.welcome')), matching: find.byType(Switch)));
    await tester.pump();
    await tester.enterText(find.byKey(const ValueKey('offers.welcome.amount')), '2000');
    await tester.tap(find.text('Enregistrer'));
    await tester.pumpAndSettle();
    final saved = verify(() => rules.save(captureAny())).captured.single as Map<String, dynamic>;
    expect(saved['offers.welcome'], {'on': true, 'amount': 2000, 'min': 10000, 'days': 7});
    expect((saved['offers.referral'] as Map)['on'], false);
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('console : ventes prêtes, ouvrir, inviter', (tester) async {
    when(() => repo.seasons()).thenAnswer(
      (_) async => [
        SeasonSale(id: 's1', name: 'Vente de Noël', startsAt: DateTime(2027, 12, 10), endsAt: DateTime(2027, 12, 25)),
        SeasonSale(
          id: 's2',
          name: 'Fête des mères',
          startsAt: DateTime(2027, 5, 17),
          endsAt: DateTime(2027, 5, 30),
          active: true,
          state: 'planned',
        ),
      ],
    );
    when(() => repo.saveSeason(any())).thenAnswer((_) async {});
    when(() => repo.inviteSeason(any())).thenAnswer((_) async => 2);
    await pump(tester, const AdminSeasonsPage());
    expect(find.text('Coupée'), findsOneWidget);
    expect(find.byKey(const ValueKey('invite-s1')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('invite-s2')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Inviter'));
    await tester.pumpAndSettle();
    verify(() => repo.inviteSeason('s2')).called(1);
    await tester.pump(const Duration(seconds: 5));
    await tester.tap(find.text('Vente de Noël'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(Switch));
    await tester.pump();
    await tester.tap(find.text('Enregistrer'));
    await tester.pumpAndSettle();
    final s = verify(() => repo.saveSeason(captureAny())).captured.single as SeasonSale;
    expect((s.id, s.active, s.name), ('s1', true, 'Vente de Noël'));
    await tester.pump(const Duration(seconds: 5));
  });
}
