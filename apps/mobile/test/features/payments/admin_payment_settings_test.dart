import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:burkibuy/core/supabase/providers.dart';
import 'package:burkibuy/design_system/components/mm_toast.dart';
import 'package:burkibuy/features/admin/data/settings_repository.dart';
import 'package:burkibuy/features/admin/presentation/admin_settings_page.dart';
import 'package:burkibuy/features/payments/mobile_money.dart';

class _S extends Mock implements SettingsRepository {}

class _M extends Mock implements MobileMoneyRepository {}

const _settings = ShopSettings(
  deliveryEnabled: true,
  pickupEnabled: true,
  pickupPlace: '',
  whatsapp: '+22667402044',
  defaultFee: null,
  cityFees: {},
  cancel: CancelRule.received,
  prefix: 'BB-',
  digits: 6,
  cities: ['Ouagadougou'],
);

void main() {
  setUpAll(() => registerFallbackValue(<MobileMoneyMethod>[]));
  tearDown(MmToast.hide);

  testWidgets('Paramètres › Paiements : Orange, Moov et captures sur un écran, un seul enregistrement (D105)', (
    tester,
  ) async {
    final s = _S();
    final m = _M();
    when(s.get).thenAnswer((_) async => _settings);
    when(m.methods).thenAnswer(
      (_) async => const [
        MobileMoneyMethod(
          code: 'orange_money',
          enabled: true,
          number: '+22667402044',
          holder: 'KOURA Toussaint',
          ussd: '*144*2*1*{numero}*{montant}#',
        ),
        MobileMoneyMethod(code: 'moov_money', enabled: false, number: ''),
      ],
    );
    when(() => m.saveMethods(any(), proofsEnabled: any(named: 'proofsEnabled'))).thenAnswer((_) async {});
    tester.view.physicalSize = const Size(1080, 4400);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          settingsRepositoryProvider.overrideWithValue(s),
          mobileMoneyRepositoryProvider.overrideWithValue(m),
          myPermissionsProvider.overrideWith((ref) async => {'settings.manage'}),
        ],
        child: const MaterialApp(home: AdminSettingsSectionPage(section: SettingsSection.payments)),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Proposé aux clients'), findsOneWidget);
    expect(find.text('Non proposé'), findsOneWidget);
    expect(find.text('*144*2*1*67402044*12500#'), findsOneWidget);
    await tester.enterText(find.byKey(const ValueKey('number-orange_money')), '70000001');
    await tester.pump();
    expect(find.text('*144*2*1*70000001*12500#'), findsOneWidget, reason: 'aperçu du code mis à jour');
    await tester.tap(find.byKey(const ValueKey('proofs')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('mm-save')));
    await tester.pumpAndSettle();
    final captured = verify(() => m.saveMethods(captureAny(), proofsEnabled: false)).captured.single;
    final orange = (captured as List<MobileMoneyMethod>).first;
    expect((orange.number, orange.enabled), ('+22670000001', true));
    expect(find.text('Paiements enregistrés.'), findsOneWidget);
  });

  testWidgets('Paramètres › Paiements : numéro invalide d’un moyen proposé refusé', (tester) async {
    final s = _S();
    final m = _M();
    when(s.get).thenAnswer((_) async => _settings);
    when(m.methods).thenAnswer((_) async => const [MobileMoneyMethod(code: 'moov_money', enabled: true, number: '12')]);
    tester.view.physicalSize = const Size(1080, 4400);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          settingsRepositoryProvider.overrideWithValue(s),
          mobileMoneyRepositoryProvider.overrideWithValue(m),
          myPermissionsProvider.overrideWith((ref) async => {'settings.manage'}),
        ],
        child: const MaterialApp(home: AdminSettingsSectionPage(section: SettingsSection.payments)),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('mm-save')));
    await tester.pumpAndSettle();
    expect(find.textContaining('Moov Money : numéro invalide'), findsOneWidget);
    verifyNever(() => m.saveMethods(any(), proofsEnabled: any(named: 'proofsEnabled')));
  });
}
