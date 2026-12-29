import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:burkibuy/features/catalog/domain/shop_display.dart';
import 'package:burkibuy/features/catalog/presentation/shop/shop_providers.dart';
import 'package:burkibuy/core/supabase/providers.dart';
import 'package:burkibuy/design_system/components/mm_toast.dart';
import 'package:burkibuy/features/orders/presentation/order_detail_page.dart' show externalLinkLauncherProvider;
import 'package:burkibuy/features/payments/admin_payment_proofs_page.dart';
import 'package:burkibuy/features/payments/mobile_money.dart';
import 'package:burkibuy/features/payments/mobile_money_widgets.dart';

class _Repo extends Mock implements MobileMoneyRepository {}

const _methods = [
  MobileMoneyMethod(
    code: 'orange_money',
    enabled: true,
    number: '+22667402044',
    holder: 'KOURA Toussaint',
    ussd: '*144*2*1*{numero}*{montant}#',
  ),
  MobileMoneyMethod(
    code: 'moov_money',
    enabled: true,
    number: '+22671222228',
    holder: 'KOURA Toussaint',
    ussd: '*555*2*1*{numero}*{montant}#',
  ),
];

void main() {
  setUpAll(() => registerFallbackValue(Uint8List(0)));
  tearDown(MmToast.hide);

  test('numéro local lisible', () {
    expect(_methods.first.localNumber, '67 40 20 44');
    expect(_methods.last.label, 'Moov Money');
    expect(_methods.last.dialCode(12500), '*555*2*1*71222228*12500#');
  });

  testWidgets('client : numéros, code à composer, envoi de la capture', (tester) async {
    final repo = _Repo();
    final dialed = <Uri>[];
    when(repo.methods).thenAnswer((_) async => _methods);
    when(() => repo.proofs('o1')).thenAnswer((_) async => const []);
    when(
      () => repo.submit(
        orderId: any(named: 'orderId'),
        method: any(named: 'method'),
        amountFcfa: any(named: 'amountFcfa'),
        bytes: any(named: 'bytes'),
        extension: any(named: 'extension'),
      ),
    ).thenAnswer((_) async {});
    tester.view.physicalSize = const Size(1080, 3200);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          mobileMoneyRepositoryProvider.overrideWithValue(repo),
          externalLinkLauncherProvider.overrideWithValue((u) async {
            dialed.add(u);
            return true;
          }),
          proofPickerProvider.overrideWithValue(
            ({required camera}) async => (bytes: Uint8List.fromList(_png), extension: 'png'),
          ),
        ],
        child: const MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: MobileMoneyPayment(orderId: 'o1', amountFcfa: 6000, orderNumber: 'BB-000001'),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('67 40 20 44'), findsOneWidget);
    expect(find.text('71 22 22 28'), findsOneWidget);
    expect(find.text('au nom de KOURA Toussaint'), findsNWidgets(2));
    await tester.tap(find.byKey(const ValueKey('dial-orange_money')));
    expect(Uri.decodeComponent(dialed.single.path), '*144*2*1*67402044*6000#');
    await tester.tap(find.byKey(const ValueKey('send-proof')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('proof-send')));
    await tester.pumpAndSettle();
    expect(find.text('Ajoutez la capture de la transaction.'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('proof-gallery')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('proof-send')));
    await tester.pumpAndSettle();
    verify(
      () => repo.submit(
        orderId: 'o1',
        method: 'orange_money',
        amountFcfa: 6000,
        bytes: any(named: 'bytes'),
        extension: 'png',
      ),
    ).called(1);
  });

  testWidgets('captures désactivées dans la console (lot F2) : pas de bouton d’envoi', (tester) async {
    final repo = _Repo();
    when(repo.methods).thenAnswer((_) async => _methods);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          mobileMoneyRepositoryProvider.overrideWithValue(repo),
          shopDisplayProvider.overrideWith((ref) async => const ShopDisplay(proofsEnabled: false)),
        ],
        child: const MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: MobileMoneyPayment(orderId: 'o1', amountFcfa: 6000, orderNumber: 'BB-000001'),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('mobile-money')), findsOneWidget);
    expect(find.byKey(const ValueKey('send-proof')), findsNothing);
  });

  testWidgets('console : capture commune, l’équipe coche les parties qui font le montant lu', (tester) async {
    final repo = _Repo();
    final pending = PendingProof(
      id: 'p2',
      orderId: 'o1',
      number: 'BB-000126',
      method: 'orange_money',
      amountFcfa: 32000,
      customer: 'Issa Kaboré',
      balanceFcfa: 45500,
      createdAt: DateTime(2026, 12, 29),
      groupWide: true,
      parts: const [
        (id: 'a', number: 'BB-000126-1', shop: 'Awa Mode', dueFcfa: 19000, awaitingPayment: true, intended: true),
        (id: 'b', number: 'BB-000126-2', shop: 'Faso Électro', dueFcfa: 13500, awaitingPayment: false, intended: false),
        (id: 'c', number: 'BB-000126-3', shop: 'Sanou Déco', dueFcfa: 13000, awaitingPayment: true, intended: false),
      ],
    );
    when(repo.pending).thenAnswer((_) async => [pending]);
    when(() => repo.list(status: 'pending'))
        .thenAnswer((_) async => (items: [pending], counts: {'all': 1, 'pending': 1, 'validated': 0, 'rejected': 0}));
    when(() => repo.review('p2', accept: true, amountFcfa: 32000, parts: any(named: 'parts')))
        .thenAnswer((_) async => 'REC-000008');
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          mobileMoneyRepositoryProvider.overrideWithValue(repo),
          myPermissionsProvider.overrideWith((ref) async => {'payments.record'}),
        ],
        child: const MaterialApp(home: AdminPaymentProofsPage()),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('validate-p2')));
    await tester.pumpAndSettle();
    FilledButton confirm() => tester.widget<FilledButton>(find.byKey(const ValueKey('validate-confirm')));
    expect(confirm().onPressed, isNull, reason: 'pré-cochée : 19 000 F, différent de 32 000 F');
    await tester.tap(find.byKey(const ValueKey('proof-part-BB-000126-3')));
    await tester.pumpAndSettle();
    expect(confirm().onPressed, isNotNull, reason: '19 000 + 13 000 = 32 000');
    await tester.tap(find.byKey(const ValueKey('validate-confirm')));
    await tester.pumpAndSettle();
    final parts =
        verify(() => repo.review('p2', accept: true, amountFcfa: 32000, parts: captureAny(named: 'parts')))
                .captured
                .single
            as List<String>;
    expect((parts..sort()).join(','), 'a,c');
  });

  testWidgets('console : valider une capture au montant constaté', (tester) async {
    final repo = _Repo();
    final pending = PendingProof(
      id: 'p1',
      orderId: 'o1',
      number: 'BB-000001',
      method: 'orange_money',
      amountFcfa: 6000,
      customer: 'Awa Zongo',
      balanceFcfa: 6000,
      createdAt: DateTime(2026, 12, 16),
    );
    when(repo.pending).thenAnswer((_) async => [pending]);
    when(() => repo.list(status: 'pending'))
        .thenAnswer((_) async => (items: [pending], counts: {'all': 1, 'pending': 1, 'validated': 0, 'rejected': 0}));
    when(() => repo.review('p1', accept: true, amountFcfa: 5000, parts: null)).thenAnswer((_) async => 'REC-000007');
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          mobileMoneyRepositoryProvider.overrideWithValue(repo),
          myPermissionsProvider.overrideWith((ref) async => {'payments.record'}),
        ],
        child: const MaterialApp(home: AdminPaymentProofsPage()),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('BB-000001'), findsOneWidget);
    expect(find.text('Awa Zongo'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('validate-p1')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('validate-amount')), '5000');
    await tester.tap(find.byKey(const ValueKey('validate-confirm')));
    await tester.pumpAndSettle();
    verify(() => repo.review('p1', accept: true, amountFcfa: 5000, parts: null)).called(1);
    expect(find.text('Paiement enregistré : reçu REC-000007.'), findsOneWidget);
    await tester.pump(const Duration(seconds: 2)); // libération différée du champ de saisie
  });

  testWidgets('console : toutes les captures (correction du 19/12/2026) avec client, commande, heure et vérification', (
    tester,
  ) async {
    final repo = _Repo();
    // Un seul bouchon : « À vérifier » est vide, « Toutes » renvoie l'historique.
    when(() => repo.list(status: any(named: 'status'))).thenAnswer(
      (inv) async => (
        items: [
          if (inv.namedArguments[#status] == null) ...[
            PendingProof.fromJson({
              'id': 'p2',
              'order_id': 'o2',
              'number': 'BB-000002',
              'method': 'moov_money',
              'amount_fcfa': 8000,
              'customer': 'Zongo Awa',
              'customer_id': 'c1',
              'created_at': '2026-12-18T09:05:00Z',
              'status': 'validated',
              'reviewed_at': '2026-12-18T10:30:00Z',
              'reviewed_by': 'Ouédraogo Ali',
              'receipt_number': 'REC-000009',
              'validated_fcfa': 8000,
            }),
            PendingProof.fromJson({
              'id': 'p3',
              'order_id': 'o3',
              'number': 'BB-000003',
              'method': 'orange_money',
              'amount_fcfa': 5000,
              'customer': 'Sawadogo Issa',
              'created_at': '2026-12-17T08:00:00Z',
              'status': 'rejected',
              'reject_reason': 'Montant illisible',
            }),
          ],
        ],
        counts: {'all': 2, 'pending': 0, 'validated': 1, 'rejected': 1},
      ),
    );
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          mobileMoneyRepositoryProvider.overrideWithValue(repo),
          myPermissionsProvider.overrideWith((ref) async => {'payments.record'}),
        ],
        child: const MaterialApp(home: AdminPaymentProofsPage()),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Aucune capture à vérifier'), findsOneWidget);
    await tester.ensureVisible(find.byKey(const ValueKey('proofs-filter-all')));
    await tester.tap(find.byKey(const ValueKey('proofs-filter-all')));
    await tester.pumpAndSettle();
    expect(find.text('Toutes (2)'), findsOneWidget);
    expect(find.text('Zongo Awa'), findsOneWidget);
    expect(find.text('BB-000002'), findsOneWidget);
    expect(find.text('Envoyée le 18/12/2026 à 09:05'), findsOneWidget);
    expect(find.textContaining('Validée le 18/12/2026 à 10:30 par Ouédraogo Ali · reçu REC-000009'), findsOneWidget);
    expect(find.textContaining('Montant illisible'), findsOneWidget);
    expect(find.byKey(const ValueKey('validate-p2')), findsNothing);
  });
}

const _png = <int>[
  0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44, 0x52, //
  0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01, 0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4, 0x89,
  0x00, 0x00, 0x00, 0x0D, 0x49, 0x44, 0x41, 0x54, 0x78, 0x9C, 0x63, 0xF8, 0xCF, 0xC0, 0xF0, 0x1F, 0x00,
  0x05, 0x00, 0x01, 0xFF, 0x89, 0x99, 0x3D, 0x1D, 0x00, 0x00, 0x00, 0x00, 0x49, 0x45, 0x4E, 0x44, 0xAE,
  0x42, 0x60, 0x82,
];
