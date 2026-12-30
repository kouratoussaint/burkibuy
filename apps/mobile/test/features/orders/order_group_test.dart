import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:burkibuy/features/catalog/presentation/shop/shop_widgets.dart' show catalogImageLoaderProvider;
import 'package:burkibuy/features/orders/data/orders_repository.dart';
import 'package:burkibuy/features/orders/presentation/checkout_page.dart';
import 'package:burkibuy/features/orders/presentation/order_detail_page.dart';
import 'package:burkibuy/features/orders/presentation/order_group_page.dart';
import 'package:burkibuy/features/orders/presentation/order_parts.dart';
import 'package:burkibuy/features/payments/mobile_money.dart';

class _Orders extends Mock implements OrdersRepository {}

Map<String, dynamic> _part(int n, String shop, String status, {Map<String, dynamic> extra = const {}}) => {
  'id': 'o$n',
  'number': 'BB-000123-$n',
  'group_number': 'BB-000123',
  'part': n,
  'parts': 2,
  'handed_by': 'seller',
  'shop': {'id': 's$n', 'name': shop, 'city': 'Ouagadougou'},
  'status': status,
  'fulfillment': 'delivery',
  'items_total_fcfa': 12500,
  'delivery_fee_fcfa': 1000,
  'total_fcfa': 13500,
  'balance_fcfa': 13500,
  'created_at': '2026-12-25T10:05:00Z',
  'items': [
    {'id': 'i$n', 'title': 'Article $n', 'quantity': 1, 'total_fcfa': 12500, 'lines': <dynamic>[]},
  ],
  'events': [
    {'to_status': 'received', 'created_at': '2026-12-25T10:05:00Z'},
  ],
  ...extra,
};

OrderGroup _group(List<Map<String, dynamic>> parts, {int balance = 27000, bool proof = false}) => OrderGroup.fromJson({
  'number': 'BB-000123',
  'total_fcfa': 27000,
  'balance_fcfa': balance,
  'proof_pending': proof,
  'parts': parts,
});

String _plain(String s) => s.replaceAll(RegExp(r'[\u00A0\u202F]'), ' ');

void main() {
  late _Orders orders;
  final calls = <Uri>[];
  setUp(() {
    orders = _Orders();
    calls.clear();
  });

  Future<void> pump(WidgetTester tester, OrderGroup group, {List<MobileMoneyMethod> methods = const []}) async {
    when(() => orders.group('o1')).thenAnswer((_) async => group);
    tester.view.physicalSize = const Size(1080, 4800);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ordersRepositoryProvider.overrideWithValue(orders),
          mobileMoneyMethodsProvider.overrideWith((ref) async => methods),
          paymentProofsProvider.overrideWith((ref, _) async => const []),
          supportWhatsappProvider.overrideWith((ref) async => '+22665258201'),
          externalLinkLauncherProvider.overrideWithValue((uri) async {
            calls.add(uri);
            return true;
          }),
          catalogImageLoaderProvider.overrideWithValue(
            (url, {required fit, required decodeWidth, required placeholder}) => placeholder,
          ),
        ],
        child: const MaterialApp(home: OrderGroupPage(orderId: 'o1')),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('une carte par vendeur : état, appel du livreur, annulation d’une seule partie', (tester) async {
    when(() => orders.cancel(any(), reason: any(named: 'reason'))).thenAnswer((_) async {});
    await pump(
      tester,
      _group([
        _part(
          1,
          'Faso Électro',
          'out_for_delivery',
          extra: {
            'courier': {'first_name': 'Faso Électro', 'phone': '+22670000002'},
          },
        ),
        _part(2, 'Awa Mode', 'received', extra: {'can_cancel': true}),
      ]),
    );
    expect(find.text('Commande BB-000123'), findsOneWidget);
    expect(find.text('2 livraisons en cours'), findsOneWidget);
    expect(find.text('Livraison 2 sur 2'), findsOneWidget);
    expect(find.textContaining('Le vendeur doit confirmer'), findsOneWidget);
    expect(find.text('Total des 2 parties'), findsOneWidget);
    expect(find.byKey(const ValueKey('cancel-1')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('call-1')));
    await tester.pumpAndSettle();
    expect(calls.single, Uri(scheme: 'tel', path: '+22670000002'));
    await tester.tap(find.byKey(const ValueKey('cancel-2')));
    await tester.pumpAndSettle();
    expect(find.text('Annuler les articles de Awa Mode ?'), findsOneWidget);
    await tester.tap(find.text('Annuler la commande'));
    await tester.pumpAndSettle();
    verify(() => orders.cancel('o2')).called(1);
    verify(() => orders.group('o1')).called(2);
  });

  testWidgets('partie refusée : motif, total du reste ; capture en vérification : pas de second paiement', (
    tester,
  ) async {
    const orange = MobileMoneyMethod(code: 'orange_money', enabled: true, number: '+22665258201');
    final parts = [
      _part(1, 'Faso Électro', 'approved'),
      _part(
        2,
        'Awa Mode',
        'cancelled',
        extra: {
          'events': [
            {'to_status': 'received', 'created_at': '2026-12-25T10:05:00Z'},
            {
              'to_status': 'cancelled',
              'comment': 'Refusée par le vendeur : Plus en stock',
              'created_at': '2026-12-25T11:05:00Z',
            },
          ],
        },
      ),
    ];
    await pump(tester, _group(parts, balance: 13500), methods: const [orange]);
    expect(find.text('1 livraison en cours'), findsOneWidget);
    expect(find.text('Refusée par le vendeur : Plus en stock'), findsOneWidget);
    expect(_plain(tester.widget<Text>(find.byKey(const ValueKey('group-balance'))).data!), '13 500 F');
    // Paiement de la seule partie restante (capture rattachée à la partie, 29/12/2026).
    expect(find.byKey(const ValueKey('pay-part-1')), findsOneWidget);
    expect(find.byKey(const ValueKey('pay-part-2')), findsNothing, reason: 'partie annulée');
    // Nouvelle ouverture de la page : capture en vérification pour cette partie.
    await tester.pumpWidget(const SizedBox());
    final checking = [
      _part(1, 'Faso Électro', 'approved', extra: {'part_proof_fcfa': 13500}),
      parts[1],
    ];
    await pump(tester, _group(checking, balance: 13500, proof: true), methods: const [orange]);
    expect(find.text('BurkiBuy vérifie votre capture de paiement.'), findsOneWidget);
    expect(find.byKey(const ValueKey('pay-part-1')), findsNothing);
  });

  testWidgets('partie payée d’abord, puis « J’ai bien reçu » avec les espèces', (tester) async {
    const orange = MobileMoneyMethod(code: 'orange_money', enabled: true, number: '+22665258201');
    when(() => orders.confirmReceived('o1')).thenAnswer((_) async {});
    final parts = [
      _part(
        1,
        'Faso Électro',
        'delivered',
        extra: {'can_confirm_receipt': true, 'cash_to_confirm_fcfa': 13500, 'balance_fcfa': 0},
      ),
      _part(2, 'Awa Mode', 'received', extra: {'awaiting_payment': true, 'part_proof_fcfa': 19000}),
    ];
    await pump(tester, _group(parts, balance: 19000), methods: const [orange]);
    expect(find.text('Paiement en vérification'), findsOneWidget);
    expect(find.textContaining('BurkiBuy vérifie votre capture de 19'), findsOneWidget);
    final button = find.byKey(const ValueKey('confirm-receipt-1'));
    await tester.ensureVisible(button);
    expect(
      _plain(tester.widget<Text>(find.descendant(of: button, matching: find.byType(Text))).data!),
      'J’ai bien reçu et payé 13 500 F',
    );
    await tester.tap(button);
    await tester.pumpAndSettle();
    verify(() => orders.confirmReceived('o1')).called(1);
  });

  test('message du client selon l’étape', () {
    final now = DateTime(2026, 12, 25, 14);
    OrderDetail d(String status, [Map<String, dynamic> extra = const {}]) =>
        OrderDetail.fromJson(_part(1, 'Faso', status, extra: extra));
    String? text(OrderDetail o) =>
        partClientNotice(o, now: now) == null ? null : _plain(partClientNotice(o, now: now)!.text);
    final eta = {'estimated_delivery_at': DateTime(2026, 12, 25, 16, 30).toUtc().toIso8601String()};
    expect(
      text(d('out_for_delivery', {...eta, 'balance_fcfa': 12500})),
      'Arrivée prévue avant 16:30. Préparez 12 500 F pour les articles et 1 000 F en espèces pour le livreur.',
    );
    expect(
      text(d('out_for_delivery', {...eta, 'balance_fcfa': 0})),
      'Arrivée prévue avant 16:30. Préparez 1 000 F en espèces pour le livreur.',
    );
    expect(
      text(d('out_for_delivery', {...eta, 'balance_fcfa': 0, 'delivery_apart': false})),
      'Arrivée prévue avant 16:30.',
      reason: 'ancienne commande, livraison déjà payée',
    );
    expect(
      text(d('ready_for_pickup', {'pickup_place': 'Chez Faso, Ouagadougou'})),
      startsWith('À retirer : Chez Faso'),
    );
    expect(text(d('delivered')), isNull);
    expect(partStatusLabel('delivery_failed'), 'À relivrer');
  });
}
