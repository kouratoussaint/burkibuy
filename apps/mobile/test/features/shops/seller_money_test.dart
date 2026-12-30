import 'package:burkibuy/core/supabase/providers.dart';
import 'package:burkibuy/design_system/components/mm_toast.dart';
import 'package:burkibuy/features/catalog/data/catalog_repository.dart' show CatalogFailure;
import 'package:burkibuy/features/payments/mobile_money.dart';
import 'package:burkibuy/features/payments/mobile_money_widgets.dart' show proofPickerProvider;
import 'package:burkibuy/features/shops/admin/admin_payouts_pages.dart';
import 'package:burkibuy/features/shops/admin/admin_market_settings_page.dart';
import 'package:burkibuy/features/shops/admin/market_admin.dart';
import 'package:burkibuy/features/shops/admin/payouts_admin.dart';
import 'package:burkibuy/features/shops/presentation/my_shop_page.dart';
import 'package:burkibuy/features/shops/presentation/payout_request_page.dart';
import 'package:burkibuy/features/shops/presentation/seller_money_page.dart';
import 'package:burkibuy/features/shops/presentation/seller_payouts_page.dart';
import 'package:burkibuy/features/shops/seller_money.dart';
import 'package:burkibuy/features/shops/seller_orders.dart';
import 'package:burkibuy/features/shops/shops.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';

import 'package:burkibuy/features/shops/statement.dart';

import 'money_fixtures.dart';

class _Money extends Mock implements SellerMoneyRepository {}

class _Admin extends Mock implements PayoutsAdminRepository {}

class _Market extends Mock implements MarketAdminRepository {}

void main() {
  late _Money repo;
  late _Admin admin;
  late _Market market;

  setUpAll(() => registerFallbackValue(PickedPhoto(Uint8List(0), 'jpg')));
  setUp(() {
    repo = _Money();
    admin = _Admin();
    market = _Market();
    when(repo.payouts).thenAnswer((_) async => pastPayouts);
    when(() => repo.cancel(any())).thenAnswer((_) async {});
    when(() => repo.saveIdentity(any(), any(), any())).thenAnswer((_) async {});
    when(
      () => repo.request(
        amountFcfa: any(named: 'amountFcfa'),
        method: any(named: 'method'),
        phone: any(named: 'phone'),
        holder: any(named: 'holder'),
      ),
    ).thenAnswer((_) async {});
    when(
      () => repo.settle(
        any(),
        amountFcfa: any(named: 'amountFcfa'),
        method: any(named: 'method'),
        proof: any(named: 'proof'),
      ),
    ).thenAnswer((_) async {});
    when(() => admin.list(any())).thenAnswer((_) async => adminPayouts);
    when(() => admin.payout(any())).thenAnswer((_) async => adminPayout());
    when(() => admin.signedUrl(any())).thenAnswer((_) async => 'https://exemple.bf/a.jpg');
    when(() => admin.refuse(any(), any())).thenAnswer((_) async {});
    when(
      () => admin.pay(
        any(),
        shopId: any(named: 'shopId'),
        reference: any(named: 'reference'),
        proof: any(named: 'proof'),
      ),
    ).thenAnswer((_) async {});
    when(
      () => admin.decideSettlement(
        any(),
        accept: any(named: 'accept'),
        amountFcfa: any(named: 'amountFcfa'),
        reason: any(named: 'reason'),
      ),
    ).thenAnswer((_) async {});
    when(market.settings).thenAnswer((_) async => const MarketSettings({'payouts.debt_limit': 10000}));
    when(() => market.saveSettings(any())).thenAnswer((_) async {});
  });
  tearDown(MmToast.hide);

  Future<void> pump(
    WidgetTester tester,
    String location, {
    SellerMoney? value,
    bool blocked = false,
    Set<String> perms = const {'shops.payouts', 'shops.read', 'settings.manage'},
  }) async {
    tester.view.physicalSize = const Size(390, 1900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    when(repo.money).thenAnswer((_) async => value ?? money());
    final router = GoRouter(
      initialLocation: '/',
      routes: [
        GoRoute(
          path: '/',
          builder: (_, _) => const Scaffold(body: Text('accueil')),
        ),
        GoRoute(path: MyShopPage.route, builder: (_, _) => const MyShopPage()),
        GoRoute(path: SellerMoneyPage.route, builder: (_, _) => const SellerMoneyPage()),
        GoRoute(path: PayoutRequestPage.route, builder: (_, _) => const PayoutRequestPage()),
        GoRoute(path: SellerPayoutsPage.route, builder: (_, _) => const SellerPayoutsPage()),
        GoRoute(path: AdminPayoutsPage.route, builder: (_, _) => const AdminPayoutsPage()),
        GoRoute(
          path: AdminPayoutPage.route,
          builder: (_, s) => AdminPayoutPage(payoutId: s.pathParameters['id']!),
        ),
        GoRoute(path: AdminMarketSettingsPage.route, builder: (_, _) => const AdminMarketSettingsPage()),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sellerMoneyRepositoryProvider.overrideWithValue(repo),
          myStatementsProvider.overrideWith(
            (ref) async => [
              StatementMonth(month: DateTime(2026, 11), complete: true, salesFcfa: 86500),
              StatementMonth(month: DateTime(2026, 10), complete: true, salesFcfa: 54000),
            ],
          ),
          payoutsAdminRepositoryProvider.overrideWithValue(admin),
          marketAdminRepositoryProvider.overrideWithValue(market),
          myShopProvider.overrideWith((ref) async => shop(blocked: blocked)),
          myShopProductsProvider.overrideWith((ref, _) async => const SellerProducts(counts: {'published': 1})),
          sellerOrdersProvider.overrideWith((ref) async => const SellerOrders()),
          marketplaceInfoProvider.overrideWith((ref) async => const MarketplaceInfo()),
          mobileMoneyMethodsProvider.overrideWith((ref) async => methods),
          myPermissionsProvider.overrideWith((ref) async => perms),
          shopPhotoPickerProvider.overrideWithValue((_) async => PickedPhoto(onePixel, 'png')),
          proofPickerProvider.overrideWithValue(({required camera}) async => (bytes: onePixel, extension: 'png')),
        ],
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    router.push(location).ignore();
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, String key) async {
    await tester.tap(find.byKey(ValueKey(key)));
    await tester.pumpAndSettle();
  }

  Finder money_(String s) =>
      find.byWidgetPredicate((w) => w is Text && (w.data ?? '').replaceAll(RegExp(r'[\u00A0\u202F]'), ' ').contains(s));

  test('numéro local et temps restant', () {
    final now = DateTime(2026, 12, 25, 12);
    expect(localPhone('+22670000001'), '70 00 00 01');
    expect(timeLeft(now.add(const Duration(hours: 2, minutes: 5)), now: now), 'Reste 2 h 05');
    expect(timeLeft(now.add(const Duration(minutes: 45)), now: now), 'Reste 45 min');
    expect(timeLeft(now.subtract(const Duration(minutes: 1)), now: now), 'En retard');
  });

  testWidgets('ma boutique : ligne « Mon argent »', (tester) async {
    await pump(tester, MyShopPage.route);
    expect(money_('42 850 F'), findsOneWidget);
    await tap(tester, 'my-money');
    expect(find.byType(SellerMoneyPage), findsOneWidget);
  });

  testWidgets('mon argent : disponible, en attente, mois, mouvements', (tester) async {
    await pump(tester, SellerMoneyPage.route);
    expect(
      find.textContaining('disponible dès que le client confirme, ou à la fin du délai de retour'),
      findsOneWidget,
    );
    expect(find.text('Décembre 2026'), findsOneWidget);
    expect(money_('85 650 F'), findsOneWidget);
    // En attente et déjà retiré, à côté du disponible (lot 4).
    expect(
      tester.widget<Text>(find.byKey(const ValueKey('hero-pending'))).data!.replaceAll(RegExp(r'\s'), ' '),
      '23 800 F',
    );
    expect(
      tester.widget<Text>(find.byKey(const ValueKey('hero-paid'))).data!.replaceAll(RegExp(r'\s'), ' '),
      '31 500 F',
    );
    expect(find.textContaining('Vente en espèces'), findsOneWidget);
    expect(find.text('Retrait sur Orange Money'), findsOneWidget);
    await tester.ensureVisible(find.byKey(const ValueKey('moves-payouts')));
    await tester.pumpAndSettle();
    await tap(tester, 'moves-payouts');
    expect(find.textContaining('Vente en espèces'), findsNothing);
    await tap(tester, 'ask-payout');
    expect(find.byType(PayoutRequestPage), findsOneWidget);
  });

  testWidgets('mon argent : relevés mensuels à télécharger (lot C3)', (tester) async {
    await pump(tester, SellerMoneyPage.route);
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('my-statements')),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Relevés mensuels'), findsOneWidget);
    expect(find.text('Novembre 2026'), findsOneWidget);
    expect(find.byKey(const ValueKey('statement-2026-11-01')), findsOneWidget);
    expect(find.byKey(const ValueKey('statement-2026-10-01')), findsOneWidget);
  });

  testWidgets('sous le minimum : pas de demande', (tester) async {
    await pump(tester, SellerMoneyPage.route, value: money(available: 4000));
    expect(tester.widget<FilledButton>(find.byType(FilledButton)).onPressed, isNull);
    expect(money_('à partir de 5 000 F'), findsOneWidget);
  });

  testWidgets('demande : montant contrôlé, compte ajouté, envoi', (tester) async {
    await pump(tester, PayoutRequestPage.route, value: money(withAccounts: false));
    await tap(tester, 'payout-send');
    expect(find.text('Ajoutez le numéro où recevoir l’argent.'), findsOneWidget);
    await tester.enterText(find.byKey(const ValueKey('payout-amount')), '4 000');
    await tap(tester, 'payout-send');
    expect(money_('Demandez entre 5 000 F et 42 850 F.'), findsOneWidget);
    await tap(tester, 'payout-all');
    await tap(tester, 'account-moov_money');
    await tester.enterText(find.byKey(const ValueKey('account-phone')), '53 00 00');
    await tester.enterText(find.byKey(const ValueKey('account-holder')), ' Awa  Sana ');
    await tap(tester, 'account-save');
    expect(find.text('Numéro invalide : 8 chiffres attendus.'), findsOneWidget);
    await tester.enterText(find.byKey(const ValueKey('account-phone')), '53 00 00 01');
    await tap(tester, 'account-save');
    expect(find.text('Moov Money, 53 00 00 01'), findsOneWidget);
    await tap(tester, 'payout-send');
    verify(() => repo.request(amountFcfa: 42850, method: 'moov_money', phone: '+22653000001', holder: 'Awa Sana'))
        .called(1);
    expect(find.byType(SellerPayoutsPage), findsOneWidget);
  });

  testWidgets('premier retrait : pièce d’identité recto et verso, une fois', (tester) async {
    await pump(tester, PayoutRequestPage.route, value: money(identityNeeded: true));
    expect(find.text('Votre premier retrait'), findsOneWidget);
    await tap(tester, 'identity-send');
    expect(find.text('Ajoutez le recto et le verso.'), findsOneWidget);
    for (final d in const ['id_front', 'id_back']) {
      await tap(tester, 'doc-$d');
      await tester.tap(find.text('Prendre une photo'));
      await tester.pumpAndSettle();
    }
    when(repo.money).thenAnswer((_) async => money());
    await tap(tester, 'identity-send');
    verify(() => repo.saveIdentity('s1', any(), any())).called(1);
    expect(find.byKey(const ValueKey('payout-amount')), findsOneWidget);
  });

  testWidgets('mes retraits : en cours, passés, annulation', (tester) async {
    await pump(tester, SellerPayoutsPage.route);
    expect(find.text('En cours'), findsOneWidget);
    expect(find.text('18/12/2026 à 10:42, réf. CI261218.1042'), findsOneWidget);
    expect(find.text('08/12/2026, numéro à un autre nom'), findsOneWidget);
    await tap(tester, 'cancel-payout');
    await tap(tester, 'cancel-confirm');
    verify(() => repo.cancel('p1')).called(1);
  });

  testWidgets('somme due : limite, raison, capture envoyée', (tester) async {
    await pump(tester, SellerMoneyPage.route, value: money(available: 0, pending: 0, debt: 9500));
    expect(find.text('Bientôt bloquée'), findsOneWidget);
    expect(money_('190 000 F'), findsOneWidget);
    expect(find.text('65 25 82 01'), findsOneWidget);
    expect(find.text('Disponible'), findsNothing);
    await tap(tester, 'send-settlement');
    await tap(tester, 'proof-gallery');
    await tap(tester, 'proof-send');
    final proof =
        verify(
              () => repo.settle(
                's1',
                amountFcfa: 9500,
                method: 'orange_money',
                proof: captureAny(named: 'proof'),
              ),
            ).captured.single
            as PickedPhoto;
    expect(proof.extension, 'png');
  });

  testWidgets('capture en vérification ou refusée', (tester) async {
    final base = {'amount_fcfa': 9500, 'method': 'orange_money', 'created_at': inHours(-1)};
    await pump(
      tester,
      SellerMoneyPage.route,
      value: money(available: 0, debt: 9500, settlement: {...base, 'status': 'pending'}),
    );
    expect(money_('Capture de 9 500 F en cours de vérification.'), findsOneWidget);
    expect(find.byKey(const ValueKey('send-settlement')), findsNothing);
    await pump(
      tester,
      SellerMoneyPage.route,
      value: money(available: 0, debt: 9500, settlement: {...base, 'status': 'rejected', 'reason': 'illisible'}),
    );
    expect(find.text('Capture refusée : illisible.'), findsOneWidget);
    expect(find.byKey(const ValueKey('send-settlement')), findsOneWidget);
  });

  testWidgets('boutique bloquée : comment la rouvrir', (tester) async {
    await pump(
      tester,
      MyShopPage.route,
      value: money(available: 0, pending: 0, debt: 12000, blocked: true),
      blocked: true,
    );
    expect(find.text('Bloquée'), findsOneWidget);
    expect(money_('Réglez 12 000 F pour rouvrir'), findsOneWidget);
    expect(find.text('Votre boutique est suspendue'), findsNothing);
    expect(find.text('Votre boutique rouvre toute seule dès que BurkiBuy a vérifié le paiement.'), findsOneWidget);
    expect(find.byKey(const ValueKey('my-orders')), findsOneWidget);
  });

  testWidgets('console : sans le droit, rien n’est demandé', (tester) async {
    await pump(tester, AdminPayoutsPage.route, perms: {'shops.read'});
    expect(find.textContaining('Cette page demande le droit'), findsOneWidget);
    verifyNever(() => admin.list(any()));
  });

  testWidgets('console : à envoyer, dettes, règlement vérifié', (tester) async {
    await pump(tester, AdminPayoutsPage.route);
    expect(money_('82 850 F'), findsOneWidget);
    expect(find.text('Reste 2 h 10'), findsOneWidget);
    expect(find.text('Envoyés 9'), findsOneWidget);
    expect(find.text('Bientôt bloquée'), findsOneWidget);
    await tap(tester, 'settlement-r1');
    await tester.enterText(find.byKey(const ValueKey('settlement-amount')), '11 000');
    await tap(tester, 'settlement-accept');
    verify(() => admin.decideSettlement('r1', accept: true, amountFcfa: 11000)).called(1);
    await tap(tester, 'payout-p1');
    expect(find.text('Envoyer à Awa Mode'), findsOneWidget);
  });

  testWidgets('console : retrait avec référence et capture', (tester) async {
    await pump(tester, AdminPayoutPage.routeFor('p1'));
    expect(find.text('Commission sur espèces, BB-000123-2'), findsOneWidget);
    expect(find.text('70 00 00 01'), findsOneWidget);
    await tap(tester, 'payout-paid');
    expect(find.text('Indiquez la référence de la transaction.'), findsOneWidget);
    verifyNever(
      () => admin.pay(
        any(),
        shopId: any(named: 'shopId'),
        reference: any(named: 'reference'),
      ),
    );
    await tester.enterText(find.byKey(const ValueKey('payout-reference')), ' CI261225.1540 ');
    await tap(tester, 'payout-proof');
    await tester.tap(find.text('Choisir dans la galerie'));
    await tester.pumpAndSettle();
    await tap(tester, 'payout-paid');
    verify(
      () => admin.pay(
        'p1',
        shopId: 's1',
        reference: 'CI261225.1540',
        proof: any(named: 'proof', that: isNotNull),
      ),
    ).called(1);
    expect(find.text('accueil'), findsOneWidget);
  });

  testWidgets('console : refus motivé, erreur du serveur affichée', (tester) async {
    when(() => admin.refuse(any(), any())).thenThrow(const CatalogFailure('Cette demande est déjà traitée.'));
    await pump(tester, AdminPayoutPage.routeFor('p1'));
    await tap(tester, 'payout-refuse');
    await tester.enterText(find.byKey(const ValueKey('reason')), 'Autre nom');
    await tester.pump();
    await tap(tester, 'reason-confirm');
    verify(() => admin.refuse('p1', 'Autre nom')).called(1);
    expect(find.text('Cette demande est déjà traitée.'), findsOneWidget);
  });

  testWidgets('console : retrait passé, ou sa propre boutique : pas de bouton', (tester) async {
    when(() => admin.payout(any())).thenAnswer((_) async => adminPayout(status: 'paid'));
    await pump(tester, AdminPayoutPage.routeFor('p1'));
    expect(find.text('CI261225.1540'), findsOneWidget);
    expect(find.byKey(const ValueKey('payout-paid')), findsNothing);
    when(() => admin.payout(any())).thenAnswer((_) async => adminPayout(own: true));
    await pump(tester, AdminPayoutPage.routeFor('p1'));
    expect(find.textContaining('C’est votre boutique'), findsOneWidget);
    expect(find.byKey(const ValueKey('payout-paid')), findsNothing);
  });

  testWidgets('réglages (page Place de marché) : bornes puis enregistrement', (tester) async {
    await pump(tester, AdminMarketSettingsPage.route);
    await tester.ensureVisible(find.byKey(const ValueKey('payouts.debt_warn_percent')));
    await tester.enterText(find.byKey(const ValueKey('payouts.debt_warn_percent')), '120');
    await tap(tester, 'market-save');
    expect(find.text('Prévenir le vendeur à : un nombre entre 1 et 100.'), findsOneWidget);
    await tester.enterText(find.byKey(const ValueKey('payouts.debt_warn_percent')), '90');
    await tester.enterText(find.byKey(const ValueKey('payouts.debt_limit')), '15 000');
    await tester.ensureVisible(find.byKey(const ValueKey('payouts.debt_block')));
    await tester.tap(find.byKey(const ValueKey('payouts.debt_block')));
    await tap(tester, 'market-save');
    final saved = verify(() => market.saveSettings(captureAny())).captured.single as Map<String, dynamic>;
    const money = {
      'payouts.identity_required': true,
      'payouts.debt_block': false,
      'payouts.debt_reopen': true,
      'payments.cod_default': false,
      'payouts.release_on_confirm': true,
      'returns.no_delay': false,
      'returns.window_days': 7,
      'payouts.min_amount': 5000,
      'payouts.delay_hours': 24,
      'payouts.debt_limit': 15000,
      'payouts.debt_warn_percent': 90,
    };
    expect({for (final k in money.keys) k: saved[k]}, money);
  });
}
