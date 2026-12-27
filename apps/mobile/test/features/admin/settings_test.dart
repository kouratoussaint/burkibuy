import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:burkibuy/core/supabase/providers.dart';
import 'package:burkibuy/design_system/components/mm_toast.dart';
import 'package:burkibuy/features/admin/data/settings_repository.dart';
import 'package:burkibuy/features/admin/presentation/admin_settings_page.dart';

class _Repo extends Mock implements SettingsRepository {}

const _initial = ShopSettings(
  deliveryEnabled: true,
  pickupEnabled: true,
  pickupPlace: '',
  whatsapp: '+22667402044',
  defaultFee: null,
  cityFees: {'Ouagadougou': 1000},
  cancel: CancelRule.received,
  prefix: 'BB-',
  digits: 6,
  cities: ['Ouagadougou', 'Koudougou'],
);

void main() {
  late _Repo repo;
  setUpAll(() => registerFallbackValue(_initial));
  setUp(() {
    repo = _Repo();
    when(repo.get).thenAnswer((_) async => _initial);
    when(() => repo.save(any())).thenAnswer((_) async {});
  });
  tearDown(MmToast.hide);

  Future<void> open(WidgetTester tester, SettingsSection section) async {
    await tester.tap(find.byKey(ValueKey('settings-${section.name}')));
    await tester.pumpAndSettle();
  }

  Future<void> pump(WidgetTester tester, Set<String> perms) async {
    tester.view.physicalSize = const Size(1080, 4400);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          settingsRepositoryProvider.overrideWithValue(repo),
          myPermissionsProvider.overrideWith((ref) async => perms),
        ],
        child: const MaterialApp(home: AdminSettingsPage()),
      ),
    );
    await tester.pumpAndSettle();
  }

  test('valeurs envoyées au serveur', () {
    final v = _initial.toValues();
    expect(v['orders.client_cancel_statuses'], ['received']);
    expect(v['orders.pickup_place'], isNull);
    expect(_initial.exampleNumber, 'BB-000001');
    expect(v['shop.discount_as_amount'], isTrue, reason: 'boutique en ligne enregistrée avec le reste (lot F1)');
    expect(v['shop.sales_badge_min'], 0);
    expect(v['orders.limit_qty_to_stock'], isTrue);
  });

  testWidgets('réservé à settings.manage', (tester) async {
    await pump(tester, {'orders.read'});
    expect(find.textContaining('permission'), findsOneWidget);
    verifyNever(repo.get);
  });

  testWidgets('ajoute une ville, choisit l’annulation et enregistre', (tester) async {
    await pump(tester, {'settings.manage'});
    expect(find.text('Identité de la boutique'), findsOneWidget, reason: 'menu des sections (lot F2)');
    await open(tester, SettingsSection.orders);
    expect(find.text('Ouagadougou'), findsNWidgets(2), reason: 'frais et délai de la ville');
    await tester.enterText(
      find.descendant(of: find.byKey(const ValueKey('pickup-place')), matching: find.byType(TextField)),
      'Gounghin',
    );
    await tester.tap(find.text('Ajouter une ville'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(DropdownButtonFormField<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Koudougou').last);
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('city-fee')), '2000');
    await tester.pump();
    await tester.tap(find.text('Ajouter'));
    await tester.pumpAndSettle();
    await tester.tap(find.text(CancelRule.approved.label));
    await tester.tap(find.byTooltip('Moins de chiffres'));
    await tester.pump();
    expect(find.textContaining('BB-00001 '), findsOneWidget);
    await tester.tap(find.text('Enregistrer les paramètres'));
    await tester.pumpAndSettle();
    final saved = verify(() => repo.save(captureAny())).captured.single as ShopSettings;
    expect(saved.pickupPlace, 'Gounghin');
    expect(saved.cityFees, {'Ouagadougou': 1000, 'Koudougou': 2000});
    expect(saved.cancel, CancelRule.approved);
    expect(saved.digits, 5);
    expect(find.text('Paramètres enregistrés.'), findsOneWidget);
  });

  testWidgets('Boutique en ligne (lot F1) : remise en pourcentage, seuil des ventes', (tester) async {
    await pump(tester, {'settings.manage'});
    await open(tester, SettingsSection.shop);
    await tester.ensureVisible(find.byKey(const ValueKey('discount-percent')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('discount-percent')));
    await tester.enterText(
      find.descendant(of: find.byKey(const ValueKey('sales-min')), matching: find.byType(TextField)),
      '5',
    );
    await tester.tap(find.text('Enregistrer les paramètres'));
    await tester.pumpAndSettle();
    final saved = verify(() => repo.save(captureAny())).captured.single as ShopSettings;
    expect(saved.display.discountAsAmount, isFalse);
    expect(saved.display.salesBadgeMin, 5);
    expect(saved.toValues()['share.app_url'], 'https://play.google.com/store/apps/details?id=com.fasosoft.burkibuy');
  });

  testWidgets('Lot F2 : délai de retour, messages rapides, catalogue, identité', (tester) async {
    await pump(tester, {'settings.manage'});
    await open(tester, SettingsSection.orders);
    await tester.enterText(
      find.descendant(of: find.byKey(const ValueKey('return-days')), matching: find.byType(TextField)),
      '10',
    );
    await tester.tap(find.text('Enregistrer les paramètres'));
    await tester.pumpAndSettle();
    var saved = verify(() => repo.save(captureAny())).captured.single as ShopSettings;
    expect(saved.display.returnDays, 10);
    expect(saved.toValues()['returns.window_days'], 10);

    tester.state<NavigatorState>(find.byType(Navigator).first).pop();
    await tester.pumpAndSettle();
    await open(tester, SettingsSection.texts);
    await tester.tap(find.byKey(const ValueKey('quick-add')));
    await tester.pump();
    await tester.enterText(find.byKey(const ValueKey('quick-0')), 'Prêt demain.');
    await tester.tap(find.text('Enregistrer les paramètres'));
    await tester.pumpAndSettle();
    saved = verify(() => repo.save(captureAny())).captured.single as ShopSettings;
    expect(saved.quickMessages, ['Prêt demain.']);

    tester.state<NavigatorState>(find.byType(Navigator).first).pop();
    await tester.pumpAndSettle();
    await open(tester, SettingsSection.catalog);
    expect(find.text('Tailles proposées'), findsNothing, reason: 'les tailles viennent du type de produit (B72)');
    final sizes = _initial.sizes;
    await tester.tap(find.text('Enregistrer les paramètres'));
    await tester.pumpAndSettle();
    saved = verify(() => repo.save(captureAny())).captured.single as ShopSettings;
    expect(saved.sizes, sizes, reason: 'tailles enregistrées gardées');

    tester.state<NavigatorState>(find.byType(Navigator).first).pop();
    await tester.pumpAndSettle();
    await open(tester, SettingsSection.identity);
    await tester.enterText(
      find.descendant(of: find.byKey(const ValueKey('rccm')), matching: find.byType(TextField)),
      'BF-OUA-2026-B-1',
    );
    await tester.tap(find.text('Enregistrer les paramètres'));
    await tester.pumpAndSettle();
    saved = verify(() => repo.save(captureAny())).captured.single as ShopSettings;
    expect(saved.toValues()['shop.identity'], containsPair('rccm', 'BF-OUA-2026-B-1'));
  });
}
