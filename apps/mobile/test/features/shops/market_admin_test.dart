import 'package:burkibuy/core/supabase/providers.dart';
import 'package:burkibuy/design_system/components/mm_toast.dart';
import 'package:burkibuy/features/admin/domain/admin_console.dart';
import 'package:burkibuy/features/catalog/data/catalog_repository.dart' show CatalogFailure;
import 'package:burkibuy/features/catalog/data/shop_repository.dart';
import 'package:burkibuy/features/catalog/presentation/shop/shop_providers.dart';
import 'package:burkibuy/features/catalog/presentation/shop/shop_widgets.dart' show catalogImageLoaderProvider;
import 'package:burkibuy/features/shops/admin/admin_badges_pages.dart';
import 'package:burkibuy/features/shops/admin/admin_market_settings_page.dart';
import 'package:burkibuy/features/shops/admin/admin_reports_pages.dart';
import 'package:burkibuy/features/shops/admin/admin_shops_pages.dart';
import 'package:burkibuy/features/shops/admin/market_admin.dart';
import 'package:burkibuy/features/shops/admin/shop_sheet.dart';
import 'package:burkibuy/features/catalog/data/catalog_repository.dart' show ProductSummary;
import 'package:burkibuy/features/shops/shops.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';

class _Repo extends Mock implements MarketAdminRepository {}

final _at = DateTime(2026, 12, 25, 10, 15);

AdminShop _shop({num? ownRate, String status = 'open', bool platform = false, String? banner}) => AdminShop(
  bannerPath: banner,
  id: 's1',
  name: 'Awa Mode',
  type: SellerType.individual,
  city: 'Bobo-Dioulasso',
  district: 'Belleville',
  status: status,
  createdAt: _at,
  ownerName: 'Ouédraogo Awa',
  whatsapp: '+22670000001',
  badgePending: true,
  openReports: 2,
  ownRate: ownRate,
  isPlatform: platform,
  pickup: true,
);

ShopReport _report(String id, {String status = 'open', String? product = 'p1', int minute = 40}) => ShopReport(
  id: id,
  reason: ReportReason.forbidden,
  status: status,
  createdAt: DateTime(2026, 12, 25, 10, minute),
  handledAt: status == 'open' ? null : DateTime(2026, 12, 25, 12),
  shopId: 's1',
  shopName: 'Shop Tech',
  productId: product,
  productName: product == null ? null : 'Cigarette électronique',
  productPrice: 9000,
  productOnline: true,
  details: 'Produit à la nicotine',
);

final _badge = BadgeRequest(
  id: 'b1',
  shopId: 's1',
  shopName: 'Awa Mode',
  city: 'Bobo-Dioulasso',
  type: SellerType.individual,
  createdAt: _at,
  ownerName: 'Ouédraogo Awa',
  whatsapp: '+22670000001',
  documents: const [(id: 'd1', kind: ShopDocument.idFront), (id: 'd2', kind: ShopDocument.idBack)],
);

final _robe = ProductSummary.fromList(const {
  'id': 'p1',
  'slug': 'robe',
  'name': 'Robe longue brodée',
  'status': 'published',
  'colors': 1,
  'sizes': 2,
  'price_fcfa': 18000,
  'available': 6,
  'shop_id': 's1',
  'shop_name': 'Awa Mode',
});

final _sheet = ShopSheetData.fromJson({
  'owner': {'name': null, 'email': 'awa@test.bf', 'phone': '+22670000001', 'incomplete': true},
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
  'counts': {'products': 1, 'orders': 19, 'reviews': 12},
  'money': {'available_fcfa': 45000, 'pending_fcfa': 12000, 'moves': <Object>[]},
  'to_confirm': {'count': 2, 'oldest': '2026-12-30T08:00:00Z'},
  'top': [
    {'name': 'Pagne', 'thumb': null, 'price_fcfa': 9000, 'sold': 7},
  ],
  'confirm_minutes': 130,
  'stockouts': <Object>[],
  'statements': <Object>[],
  'history': <Object>[],
});

const _settings = MarketSettings({
  'marketplace.blocked_words': ['arme'],
}, rate: 5);

class _Photos extends Mock implements ShopRepository {
  @override
  String publicUrl(String path) => 'https://exemple.test/$path';
}

void main() {
  late _Repo repo;
  setUpAll(() {
    registerFallbackValue(ReportAction.dismiss);
    registerFallbackValue(<ShopReport>[]);
    registerFallbackValue(<String, dynamic>{});
  });
  setUp(() {
    repo = _Repo();
    when(
      () => repo.shops(
        filter: any(named: 'filter'),
        search: any(named: 'search'),
        page: any(named: 'page'),
      ),
    ).thenAnswer((_) async => AdminShops(counts: const {'all': 1, 'open': 1}, items: [_shop()], generalRate: 5));
    when(() => repo.shop('s1')).thenAnswer((_) async => (shop: _shop(), generalRate: 5));
    when(() => repo.products('s1', status: any(named: 'status')))
        .thenAnswer((_) async => (items: [_robe], counts: const {'all': 1, 'published': 1, 'out': 0, 'draft': 0}));
    when(() => repo.remindShop('s1')).thenAnswer((_) async {});
    when(() => repo.reports(openOnly: true))
        .thenAnswer((_) async => [_report('r1'), _report('r2', minute: 58), _report('r3', product: null)]);
    when(() => repo.reports(openOnly: false)).thenAnswer(
      (_) async => [
        _report('r2', minute: 58),
        _report('r3', product: null),
        _report('r1'),
        _report('r0', status: 'dismissed', minute: 5),
      ],
    );
    when(() => repo.handleReports(any(), any(), any())).thenAnswer((_) async {});
    when(repo.badges).thenAnswer((_) async => [_badge]);
    when(
      () => repo.decideBadge(
        any(),
        approve: any(named: 'approve'),
        reason: any(named: 'reason'),
      ),
    ).thenAnswer((_) async {});
    when(repo.settings).thenAnswer((_) async => _settings);
    when(() => repo.saveSettings(any())).thenAnswer((_) async {});
    when(() => repo.setCommission(any(), shopId: any(named: 'shopId'))).thenAnswer((_) async {});
    when(() => repo.setCarrier(any(), any())).thenAnswer((_) async {});
    when(() => repo.setCod(any(), any())).thenAnswer((_) async {});
    when(() => repo.withdrawProduct(any(), any())).thenAnswer((_) async {});
    when(
      () => repo.setSuspended(
        any(),
        suspended: any(named: 'suspended'),
        reason: any(named: 'reason'),
      ),
    ).thenAnswer((_) async {});
  });
  tearDown(MmToast.hide);

  Future<void> pump(
    WidgetTester tester,
    String location, {
    Set<String> perms = const {'shops.read', 'shops.manage', 'shops.verify', 'shops.commission', 'settings.manage'},
    Size size = const Size(390, 1900),
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final router = GoRouter(
      initialLocation: '/',
      routes: [
        GoRoute(
          path: '/',
          builder: (_, _) => const Scaffold(body: Text('accueil')),
        ),
        GoRoute(path: AdminShopsPage.route, builder: (_, _) => const AdminShopsPage()),
        GoRoute(
          path: AdminShopPage.route,
          builder: (_, s) => AdminShopPage(shopId: s.pathParameters['id']!),
        ),
        GoRoute(path: AdminReportsPage.route, builder: (_, _) => const AdminReportsPage()),
        GoRoute(
          path: AdminReportPage.route,
          builder: (_, s) => AdminReportPage(reportId: s.pathParameters['id']!),
        ),
        GoRoute(path: AdminBadgesPage.route, builder: (_, _) => const AdminBadgesPage()),
        GoRoute(
          path: AdminBadgePage.route,
          builder: (_, s) => AdminBadgePage(requestId: s.pathParameters['id']!),
        ),
        GoRoute(path: AdminMarketSettingsPage.route, builder: (_, _) => const AdminMarketSettingsPage()),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          shopRepositoryProvider.overrideWithValue(_Photos()),
          catalogImageLoaderProvider.overrideWithValue(
            (url, {required fit, required decodeWidth, required placeholder}) => placeholder,
          ),
          marketAdminRepositoryProvider.overrideWithValue(repo),
          shopSheetProvider.overrideWith((ref, key) async => _sheet),
          myPermissionsProvider.overrideWith((ref) async => perms),
        ],
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    router.push(location).ignore();
    await tester.pumpAndSettle();
  }

  Future<void> tab(WidgetTester tester, String label) async {
    final t = find.descendant(of: find.byType(TabBar), matching: find.text(label));
    await tester.ensureVisible(t);
    await tester.pumpAndSettle();
    await tester.tap(t);
    await tester.pumpAndSettle();
  }

  test('menu : chaque droit ouvre sa tuile', () {
    List<String> routes(Set<String> perms) => [
      for (final (title, modules) in consoleMenuFor(perms))
        if (title == 'Place de marché') ...[for (final m in modules) m.route],
    ];
    expect(routes({'orders.read'}), isEmpty);
    expect(routes({'shops.read'}), ['/admin/vendeurs', '/admin/signalements']);
    expect(routes({'shops.verify'}), ['/admin/badges']);
    expect(routes({'settings.manage'}), isEmpty, reason: 'réglages de la place de marché : dans Paramètres');
    expect(routes({'shops.payouts'}), ['/admin/retraits']);
  });

  test('taux saisi et regroupement des signalements', () {
    expect(parseRate('7,5 %'), 7.5);
    expect([parseRate(''), parseRate('101'), parseRate('1,234'), parseRate('abc')], everyElement(isNull));
    expect(groupReports([_report('a'), _report('b'), _report('c', product: null)]).map((g) => g.length), [2, 1]);
  });

  testWidgets('sans droit : page fermée, rien n’est demandé au serveur', (tester) async {
    await pump(tester, AdminReportsPage.route, perms: {'orders.read'});
    expect(find.textContaining('Cette page demande le droit'), findsOneWidget);
    verifyNever(() => repo.reports(openOnly: any(named: 'openOnly')));
  });

  testWidgets('vendeurs : recherche, filtre, fiche', (tester) async {
    await pump(tester, AdminShopsPage.route);
    expect(find.text('Awa Mode'), findsOneWidget);
    expect(find.text('2 signalements'), findsOneWidget);
    await tester.enterText(find.byKey(const ValueKey('shops-search')), 'awa');
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();
    verify(() => repo.shops(filter: 'all', search: 'awa', page: 0)).called(1);
    await tester.tap(find.byKey(const ValueKey('shops-open')));
    await tester.pumpAndSettle();
    verify(() => repo.shops(filter: 'open', search: 'awa', page: 0)).called(1);
    await tester.tap(find.byKey(const ValueKey('shop-s1')));
    await tester.pumpAndSettle();
    expect(find.text('Belleville, Bobo-Dioulasso'), findsOneWidget);
    await tab(tester, 'Réglages');
    expect(find.text('Taux général, 5 %'), findsOneWidget);
  });

  testWidgets('fiche : taux propre, retrait et suspension avec motif obligatoire', (tester) async {
    // Écran haut : la fiche a aussi la tuile « Paiement » (29/12/2026).
    await pump(tester, AdminShopPage.routeFor('s1'), size: const Size(390, 2400));
    await tab(tester, 'Réglages');
    await tester.enterText(find.byKey(const ValueKey('own-rate-value')), '120');
    await tester.tap(find.byKey(const ValueKey('save-rate')));
    await tester.pumpAndSettle();
    expect(find.textContaining('entre 0 et 100'), findsOneWidget);
    await tester.enterText(find.byKey(const ValueKey('own-rate-value')), '7,5');
    await tester.tap(find.byKey(const ValueKey('save-rate')));
    await tester.pumpAndSettle();
    verify(() => repo.setCommission(7.5, shopId: 's1')).called(1);

    await tab(tester, 'Articles 1');
    expect(find.text('En ligne'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('good-p1')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('withdraw-p1')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('reason-confirm')));
    await tester.pumpAndSettle();
    verifyNever(() => repo.withdrawProduct(any(), any()));
    await tester.enterText(find.byKey(const ValueKey('reason')), ' Contrefaçon ');
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('reason-confirm')));
    await tester.pumpAndSettle();
    verify(() => repo.withdrawProduct('p1', 'Contrefaçon')).called(1);

    await tab(tester, 'Réglages');
    await tester.ensureVisible(find.byKey(const ValueKey('shop-suspend')));
    await tester.tap(find.byKey(const ValueKey('shop-suspend')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('reason')), 'Arnaque');
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('reason-confirm')));
    await tester.pumpAndSettle();
    verify(() => repo.setSuspended('s1', suspended: true, reason: 'Arnaque')).called(1);
  });

  testWidgets('fiche : bannière retirée avec motif', (tester) async {
    when(() => repo.shop(any())).thenAnswer((_) async => (shop: _shop(banner: 'boutiques/s1/a.jpg'), generalRate: 5));
    when(() => repo.removeBanner(any(), any())).thenAnswer((_) async {});
    await pump(tester, AdminShopPage.routeFor('s1'), size: const Size(390, 2800));
    await tab(tester, 'Réglages');
    await tester.tap(find.byKey(const ValueKey('banner-remove')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('banner-remove-confirm')));
    await tester.pumpAndSettle();
    verifyNever(() => repo.removeBanner(any(), any()));
    await tester.tap(find.byKey(const ValueKey('banner-reason-1')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('banner-remove-confirm')));
    await tester.pumpAndSettle();
    verify(() => repo.removeBanner('s1', 'Numéro ou paiement en dehors de BurkiBuy')).called(1);
    await tester.pump(const Duration(seconds: 6));
  });

  testWidgets('fiche : la boutique de BurkiBuy ne se suspend pas et n’a pas de commission', (tester) async {
    when(() => repo.shop('s1')).thenAnswer((_) async => (shop: _shop(platform: true), generalRate: 5));
    await pump(tester, AdminShopPage.routeFor('s1'));
    expect(find.byKey(const ValueKey('shop-suspend')), findsNothing);
    expect(find.text('Commission'), findsNothing);
    expect(find.text('Argent'), findsNothing);
    await tab(tester, 'Articles 1');
    await tester.tap(find.byKey(const ValueKey('good-p1')));
    await tester.pumpAndSettle();
    expect(find.text('Voir l’article'), findsOneWidget);
    expect(find.byKey(const ValueKey('withdraw-p1')), findsNothing);
  });

  testWidgets('fiche : résumé, relance du vendeur, onglets selon les droits (lot 3)', (tester) async {
    await pump(tester, AdminShopPage.routeFor('s1'));
    expect(find.text('4,6 sur 5'), findsOneWidget);
    expect(find.text('7 vendus'), findsOneWidget);
    expect(find.text('Confirme en 2 h 10'), findsOneWidget);
    expect(find.text('Propriétaire : nom pas encore donné'), findsOneWidget);
    expect(find.text('awa@test.bf, +22670000001'), findsOneWidget);
    expect(find.text('Commandes 19'), findsNothing, reason: 'demande le droit orders.read');
    expect(find.text('Avis 12'), findsNothing, reason: 'demande le droit catalog.manage');
    expect(find.textContaining('2 commandes à confirmer'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('shop-remind')));
    await tester.pumpAndSettle();
    verify(() => repo.remindShop('s1')).called(1);
  });

  test('délais lisibles', () {
    expect([shopDelay(45), shopDelay(130), shopDelay(120), shopDelay(4400)], ['45 min', '2 h 10', '2 h', '3 jours']);
  });

  testWidgets('signalements : un article signalé deux fois se traite en une fois', (tester) async {
    await pump(tester, AdminReportsPage.route);
    expect(find.text('À traiter 2'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('reports-done')));
    await tester.pumpAndSettle();
    expect(find.text('Classé sans suite'), findsOneWidget);
    await tester.tap(find.text('À traiter'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('report-r1')));
    await tester.pumpAndSettle();
    expect(find.text('Produit à la nicotine'), findsNWidgets(2));
    await tester.tap(find.byKey(const ValueKey('report-apply')));
    await tester.pumpAndSettle();
    expect(find.text('Indiquez le motif envoyé au vendeur.'), findsOneWidget);
    await tester.enterText(
      find.descendant(of: find.byKey(const ValueKey('report-reason')), matching: find.byType(TextField)),
      'Produit interdit',
    );
    await tester.tap(find.byKey(const ValueKey('report-apply')));
    await tester.pumpAndSettle();
    final args = verify(() => repo.handleReports(captureAny(), captureAny(), captureAny())).captured;
    expect((args[0] as List<ShopReport>).map((r) => r.id), ['r1', 'r2']);
    expect(args.sublist(1), [ReportAction.removeProduct, 'Produit interdit']);
    expect(find.text('Signalements'), findsOneWidget, reason: 'retour à la liste');
  });

  testWidgets('signalement traité ou droit de lecture seul : pas de décision', (tester) async {
    await pump(tester, AdminReportPage.routeFor('r0'));
    expect(find.textContaining('Classé sans suite, le 25/12/2026'), findsOneWidget);
    expect(find.byKey(const ValueKey('report-apply')), findsNothing);
    await pump(tester, AdminReportPage.routeFor('r1'), perms: {'shops.read'});
    expect(find.textContaining('pas de décider'), findsOneWidget);
  });

  testWidgets('badge : donné seulement après les trois contrôles, refus avec motif', (tester) async {
    await pump(tester, AdminBadgesPage.route);
    await tester.tap(find.byKey(const ValueKey('badge-b1')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('badge-approve')));
    await tester.pumpAndSettle();
    verifyNever(() => repo.decideBadge(any(), approve: true, reason: any(named: 'reason')));
    await tester.tap(find.byKey(const ValueKey('badge-refuse')));
    await tester.pumpAndSettle();
    expect(find.text('Indiquez le motif du refus.'), findsOneWidget);
    for (final c in ['Le nom est celui du compte', 'Le document est lisible', 'Il est en cours de validité']) {
      await tester.tap(find.text(c));
      await tester.pump();
    }
    await tester.tap(find.byKey(const ValueKey('badge-approve')));
    await tester.pumpAndSettle();
    verify(() => repo.decideBadge('b1', approve: true)).called(1);
    expect(find.text('Demandes de vérification'), findsOneWidget);
  });

  testWidgets('badge : pièce refusée par le serveur, message montré', (tester) async {
    when(() => repo.openDocument('d1')).thenThrow(const CatalogFailure('Document introuvable.'));
    await pump(tester, AdminBadgePage.routeFor('b1'));
    expect(find.textContaining('lisible 10 minutes'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('document-id_front')));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Document introuvable.'), findsOneWidget);
    await tester.pumpAndSettle(const Duration(seconds: 4));
  });

  testWidgets('réglages : valeurs contrôlées, mot en attente compris, commission changée', (tester) async {
    await pump(tester, AdminMarketSettingsPage.route);
    Finder number(String key) => find.descendant(of: find.byKey(ValueKey(key)), matching: find.byType(TextField));
    await tester.enterText(number('marketplace.max_photos'), '80');
    await tester.tap(find.byKey(const ValueKey('market-save')));
    await tester.pumpAndSettle();
    expect(find.text('Photos par article : un nombre entre 1 et 50.'), findsOneWidget);
    await tester.enterText(number('marketplace.max_photos'), '8');
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const ValueKey('marketplace.open_enabled')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('marketplace.open_enabled')));
    await tester.ensureVisible(find.byKey(const ValueKey('banners-verified')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('banners-verified')));
    await tester.ensureVisible(find.byKey(const ValueKey('blocked-word')));
    await tester.enterText(find.byKey(const ValueKey('blocked-word')), 'cigarette');
    await tester.ensureVisible(find.byKey(const ValueKey('general-rate')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('general-rate')), '6,5');
    await tester.tap(find.byKey(const ValueKey('market-save')));
    await tester.pumpAndSettle();
    final saved = verify(() => repo.saveSettings(captureAny())).captured.single as Map<String, dynamic>;
    expect(saved['marketplace.max_photos'], 8);
    expect(saved['marketplace.open_enabled'], isFalse);
    expect(saved['marketplace.return_days_max'], 90);
    expect(saved['marketplace.banners_enabled'], isTrue);
    expect(saved['marketplace.banners_verified_only'], isTrue);
    expect(saved['marketplace.blocked_words'], ['arme', 'cigarette']);
    verify(() => repo.setCommission(6.5)).called(1);
  });

  testWidgets('réglages : sans le droit commission, le taux ne change pas', (tester) async {
    await pump(tester, AdminMarketSettingsPage.route, perms: {'settings.manage'});
    await tester.tap(find.byKey(const ValueKey('market-save')));
    await tester.pumpAndSettle();
    verify(() => repo.saveSettings(any())).called(1);
    verifyNever(() => repo.setCommission(any(), shopId: any(named: 'shopId')));
  });

  testWidgets('place de marché, livraison des vendeurs : exceptions par ville, délais contrôlés, tout enregistré', (
    tester,
  ) async {
    when(repo.settings).thenAnswer(
      (_) async => const MarketSettings({
        'delivery.city_carriers': {'Koudougou': 'platform'},
        'delivery.lead_hours': {'Ouagadougou': 6},
        'delivery.default_lead_hours': 24,
        'address.cities': ['Banfora', 'Koudougou'],
      }),
    );
    await pump(tester, AdminMarketSettingsPage.route);
    Future<void> tapKey(String key) async {
      await tester.ensureVisible(find.byKey(ValueKey(key)));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(ValueKey(key)));
      await tester.pumpAndSettle();
    }

    expect(find.text('Boutique et client à Ouagadougou'), findsOneWidget);
    await tapKey('add-city');
    await tester.tap(find.text('Banfora'));
    await tester.pumpAndSettle();
    await tapKey('city-Koudougou');
    Finder field(String key) => find.descendant(of: find.byKey(ValueKey(key)), matching: find.byType(TextField));
    await tester.enterText(field('remind-hours'), '8');
    await tapKey('market-save');
    expect(find.text('Le rappel au vendeur vient avant l’alerte à BurkiBuy.'), findsOneWidget);
    await tester.enterText(field('remind-hours'), '3');
    await tapKey('auto-cancel');
    await tapKey('market-save');
    final saved = verify(() => repo.saveSettings(captureAny())).captured.single as Map<String, dynamic>;
    expect(
      {
        for (final k in saved.keys.where((k) => k.startsWith('delivery.') || k.startsWith('orders.seller')))
          k: saved[k],
      },
      {
        'delivery.default_carrier': 'seller',
        'delivery.city_carriers': {'Koudougou': 'seller', 'Banfora': 'platform'},
        'delivery.lead_hours': {'Ouagadougou': 6},
        'delivery.default_lead_hours': 24,
        'orders.seller_remind_hours': 3,
        'orders.seller_alert_hours': 6,
        'orders.seller_auto_cancel': true,
      },
    );
    // Une seule page, un seul enregistrement : les réglages de la place de marché et de l'argent partent ensemble.
    expect(saved['marketplace.max_photos'], isNotNull);
    expect(saved['payouts.min_amount'], 5000);
    // Lot C3 : rappels « J'ai bien reçu », 24 h puis 48 h par défaut.
    expect(
      [
        saved['orders.receipt_reminder'],
        saved['orders.receipt_remind_hours'],
        saved['orders.receipt_remind_again_hours'],
      ],
      [true, 24, 48],
    );
  });

  testWidgets('fiche vendeur : qui livre cette boutique', (tester) async {
    await pump(tester, AdminShopPage.routeFor('s1'), size: const Size(390, 2400));
    await tab(tester, 'Réglages');
    await tester.tap(find.byKey(const ValueKey('carrier-platform')));
    await tester.pumpAndSettle();
    verify(() => repo.setCarrier('s1', 'platform')).called(1);
    // Paiement à la livraison de cette boutique (29/12/2026).
    await tester.ensureVisible(find.byKey(const ValueKey('shop-cod')));
    await tester.tap(find.byKey(const ValueKey('shop-cod')));
    await tester.pumpAndSettle();
    verify(() => repo.setCod('s1', true)).called(1);
  });
}
