import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:monmood/core/supabase/providers.dart';
import 'package:monmood/design_system/components/mm_toast.dart';
import 'package:monmood/features/admin/data/settings_repository.dart';
import 'package:monmood/features/admin/presentation/admin_settings_page.dart';

class _Repo extends Mock implements SettingsRepository {}

const _initial = ShopSettings(
  deliveryEnabled: true,
  pickupEnabled: true,
  pickupPlace: '',
  whatsapp: '+22667402044',
  defaultFee: null,
  cityFees: {'Ouagadougou': 1000},
  cancel: CancelRule.received,
  prefix: 'MM-',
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
    expect(_initial.exampleNumber, 'MM-000001');
  });

  testWidgets('réservé à settings.manage', (tester) async {
    await pump(tester, {'orders.read'});
    expect(find.textContaining('permission'), findsOneWidget);
    verifyNever(repo.get);
  });

  testWidgets('ajoute une ville, choisit l’annulation et enregistre', (tester) async {
    await pump(tester, {'settings.manage'});
    expect(find.text('Ouagadougou'), findsOneWidget);
    await tester.enterText(find.byType(TextField).first, 'Gounghin');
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
    expect(find.textContaining('MM-00001 '), findsOneWidget);
    await tester.tap(find.text('Enregistrer les paramètres'));
    await tester.pumpAndSettle();
    final saved = verify(() => repo.save(captureAny())).captured.single as ShopSettings;
    expect(saved.pickupPlace, 'Gounghin');
    expect(saved.cityFees, {'Ouagadougou': 1000, 'Koudougou': 2000});
    expect(saved.cancel, CancelRule.approved);
    expect(saved.digits, 5);
    expect(find.text('Paramètres enregistrés.'), findsOneWidget);
  });
}
