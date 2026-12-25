import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:burkibuy/design_system/components/mm_toast.dart';
import 'package:burkibuy/features/orders/data/orders_repository.dart';
import 'package:burkibuy/features/orders/presentation/checkout_page.dart';
import 'package:burkibuy/features/orders/presentation/order_detail_page.dart';
import 'package:burkibuy/features/orders/presentation/order_tracking_widgets.dart';

class _Orders extends Mock implements OrdersRepository {}

/// Réponse de get_order (forme du test pgTAP 15).
Map<String, dynamic> _json({
  String status = 'received',
  bool canCancel = true,
  bool canRequestChange = true,
  List<Map<String, dynamic>> requests = const [],
}) => {
  'id': 'o1',
  'number': 'BB-000001',
  'status': status,
  'fulfillment': 'delivery',
  'address': {'label': 'Maison', 'city': 'Bobo-Dioulasso', 'district': 'Sarfalao', 'landmark': 'Portail bleu'},
  'contact_phone': '+22670000001',
  'note': 'Après 17 h',
  'items_total_fcfa': 6312,
  'delivery_fee_fcfa': 2500,
  'total_fcfa': 8812,
  'is_sample_pricing': true,
  'created_at': '2026-12-15T09:30:00Z',
  'pickup_place': null,
  'can_cancel': canCancel,
  'can_request_change': canRequestChange,
  'items': [
    {
      'id': 'i1',
      'position': 1,
      'product_name': 'T-shirt',
      'title': 'Maillot BF',
      'quantity': 2,
      'total_fcfa': 6312,
      'techniques': {'poitrine': 'dtf'},
      'creation_version_id': 'cv1',
      'template_version_id': null,
      'version_no': 1,
      'newer_version_no': 2,
      'lines': [
        {'size': 'M', 'color_name': 'Noir', 'quantity': 2},
      ],
    },
  ],
  'events': [
    {'to_status': 'received', 'comment': 'Commande reçue', 'created_at': '2026-12-15T09:30:00Z'},
  ],
  'change_requests': requests,
};

void main() {
  late _Orders repo;
  final opened = <Uri>[];
  setUp(() {
    repo = _Orders();
    when(() => repo.cancel(any(), reason: any(named: 'reason'))).thenAnswer((_) async {});
    when(
      () => repo.requestChange(
        any(),
        message: any(named: 'message'),
        orderItemId: any(named: 'orderItemId'),
        proposeLatestVersion: any(named: 'proposeLatestVersion'),
      ),
    ).thenAnswer((_) async {});
    when(() => repo.withdrawChangeRequest(any())).thenAnswer((_) async {});
    when(repo.myOrders).thenAnswer((_) async => const []);
  });
  tearDown(MmToast.hide);

  Future<void> pump(WidgetTester tester, Map<String, dynamic> json) async {
    when(() => repo.detail('o1')).thenAnswer((_) async => OrderDetail.fromJson(json));
    tester.view.physicalSize = const Size(1080, 4400);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ordersRepositoryProvider.overrideWithValue(repo),
          supportWhatsappProvider.overrideWith((ref) async => '+22667402044'),
          externalLinkLauncherProvider.overrideWithValue((uri) async {
            opened.add(uri);
            return true;
          }),
        ],
        child: const MaterialApp(home: OrderDetailPage(orderId: 'o1')),
      ),
    );
    await tester.pumpAndSettle();
  }

  test('frise : étapes selon le mode de remise', () {
    expect(orderSteps(Fulfillment.pickup).last, 'Retirée');
    expect(orderStepIndex('human_review'), 0);
    expect(orderStepIndex('approved'), 1);
    expect(orderStepIndex('out_for_delivery'), 3);
    expect(orderStepIndex('cancelled'), isNull);
  });

  testWidgets('message de la boutique sous le statut et sous son étape', (tester) async {
    await pump(tester, {
      ..._json(status: 'approved'),
      'step_messages': [
        {
          'to_status': 'approved',
          'message': 'Votre article part en impression, il sera prêt demain matin.',
          'at': '2026-12-15T10:10:00Z',
          'author': 'Moussa',
        },
      ],
    });
    expect(find.byKey(const ValueKey('current-message')), findsOneWidget);
    expect(
      find.text('Votre article part en impression, il sera prêt demain matin.'),
      findsNWidgets(2),
      reason: 'sous le statut et dans la frise',
    );
    expect(find.textContaining('Moussa, BurkiBuy'), findsWidgets);
  });

  testWidgets('suivi : statut, frise, articles, adresse figée, montant, historique', (tester) async {
    await pump(tester, _json());
    expect(find.text('Commande BB-000001'), findsOneWidget);
    expect(find.text('Commande reçue'), findsWidgets);
    expect(find.text('La boutique va confirmer votre commande.'), findsOneWidget);
    expect(find.byType(OrderTimeline), findsOneWidget);
    expect(find.text('Livrée'), findsOneWidget);
    expect(find.text('Maillot BF'), findsOneWidget);
    expect(find.text('T-shirt · ma création, version 1'), findsOneWidget);
    expect(find.text('M · Noir × 2'), findsOneWidget);
    expect(find.text('Maison · Bobo-Dioulasso'), findsOneWidget);
    expect(find.text('Note : Après 17 h'), findsOneWidget);
    expect(find.text('Paiement à la réception.'), findsOneWidget);
    expect(find.text('Demander une modification'), findsOneWidget);
    expect(find.text('Annuler la commande'), findsOneWidget);
  });

  testWidgets('annulation confirmée avec motif', (tester) async {
    await pump(tester, _json());
    await tester.tap(find.text('Annuler la commande'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, 'Erreur de taille');
    await tester.tap(find.descendant(of: find.byType(AlertDialog), matching: find.text('Annuler la commande')));
    await tester.pumpAndSettle();
    verify(() => repo.cancel('o1', reason: 'Erreur de taille')).called(1);
  });

  testWidgets('demande de modification avec la version 2 proposée', (tester) async {
    await pump(tester, _json());
    await tester.tap(find.text('Demander une modification'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, 'Écrire BF plus grand');
    await tester.tap(find.text('Proposer ma version 2'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Envoyer la demande'));
    await tester.pumpAndSettle();
    verify(
      () => repo.requestChange('o1', message: 'Écrire BF plus grand', orderItemId: 'i1', proposeLatestVersion: true),
    ).called(1);
  });

  testWidgets('demande en attente : écart de prix affiché, retrait possible', (tester) async {
    await pump(
      tester,
      _json(
        canRequestChange: false,
        requests: [
          {
            'id': 'r1',
            'message': 'Finalement sans impression.',
            'status': 'pending',
            'order_item_id': 'i1',
            'price_delta_fcfa': -3312,
            'proposed_version_no': 2,
            'decision_note': null,
            'created_at': '2026-12-15T10:00:00Z',
          },
        ],
      ),
    );
    expect(find.text('En attente de réponse de la boutique'), findsOneWidget);
    expect(
      find.byWidgetPredicate(
        (w) => w is Text && (w.data ?? '').replaceAll(' ', ' ') == 'Version 2 proposée · écart de prix : −3 312 FCFA',
      ),
      findsOneWidget,
    );
    expect(find.text('Demander une modification'), findsNothing);
    await tester.tap(find.text('Retirer la demande'));
    await tester.pumpAndSettle();
    verify(() => repo.withdrawChangeRequest('r1')).called(1);
  });

  testWidgets('commande annulée : bandeau, seul le contact reste', (tester) async {
    await pump(tester, _json(status: 'cancelled', canCancel: false, canRequestChange: false));
    expect(find.text('Cette commande est annulée.'), findsOneWidget);
    expect(find.text('Annuler la commande'), findsNothing);
    expect(find.text('Demander une modification'), findsNothing);
    expect(find.text('Contacter la boutique'), findsOneWidget);
  });

  testWidgets('« Contacter la boutique » ouvre WhatsApp au numéro M11 avec la commande citée', (tester) async {
    opened.clear();
    await pump(tester, _json());
    await tester.tap(find.text('Contacter la boutique'));
    await tester.pumpAndSettle();
    expect(opened.single.host, 'wa.me');
    expect(opened.single.path, '/22667402044');
    expect(opened.single.queryParameters['text'], contains('BB-000001'));
  });

  group('Suivi v2 (lot 10.2)', () {
    testWidgets('en livraison : bandeau, frise datée, carte du livreur avec appel et WhatsApp', (tester) async {
      await pump(tester, {
        ..._json(status: 'out_for_delivery'),
        'courier': {'first_name': 'Ali', 'phone': '+22670000009'},
        'estimated_delivery_at': DateTime.now().add(const Duration(hours: 2)).toUtc().toIso8601String(),
        'lead_hours': 24,
      });
      expect(find.text('En route vers vous'), findsOneWidget);
      expect(find.text('Ali'), findsOneWidget);
      await tester.tap(find.byTooltip('Appeler Ali'));
      await tester.tap(find.byTooltip('Écrire à Ali sur WhatsApp'));
      expect(opened.map((u) => u.toString()), containsAll(['tel:+22670000009', 'https://wa.me/22670000009']));
      expect(find.byType(OrderTimeline), findsOneWidget);
    });

    testWidgets('avant la livraison : arrivée estimée selon le délai de la ville', (tester) async {
      await pump(tester, {
        ..._json(status: 'approved'),
        'estimated_delivery_at': DateTime.now().add(const Duration(days: 1)).toUtc().toIso8601String(),
        'lead_hours': 24,
      });
      expect(find.text('Arrivée estimée demain'), findsOneWidget);
      expect(find.textContaining('24 h après la confirmation'), findsOneWidget);
      expect(find.text('Ali'), findsNothing);
    });

    testWidgets('commande livrée : « Racheter » remet les articles au panier', (tester) async {
      when(() => repo.detail('o1')).thenAnswer(
        (_) async => OrderDetail.fromJson({
          ..._json(status: 'delivered', canCancel: false, canRequestChange: false),
          'items': [
            for (final i in (_json()['items'] as List).cast<Map<String, dynamic>>()) {...i, 'product_id': 'p1'},
          ],
        }),
      );
      when(() => repo.reorder('o1')).thenAnswer((_) async => (added: 1, skipped: 0));
      tester.view.physicalSize = const Size(1080, 4400);
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.reset);
      final router = GoRouter(
        initialLocation: '/commandes/o1',
        routes: [
          GoRoute(
            path: '/commandes/:id',
            builder: (_, _) => const OrderDetailPage(orderId: 'o1'),
          ),
          GoRoute(
            path: '/panier',
            builder: (_, _) => const Scaffold(body: Text('Écran panier')),
          ),
        ],
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            ordersRepositoryProvider.overrideWithValue(repo),
            supportWhatsappProvider.overrideWith((ref) async => '+22667402044'),
          ],
          child: MaterialApp.router(routerConfig: router),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('reorder')));
      await tester.pumpAndSettle();
      verify(() => repo.reorder('o1')).called(1);
      expect(find.text('Écran panier'), findsOneWidget);
    });

    test('jour lisible', () {
      final now = DateTime(2026, 12, 16, 10);
      expect(friendlyDay(DateTime(2026, 12, 16, 18), now: now), 'aujourd\'hui');
      expect(friendlyDay(DateTime(2026, 12, 17, 18), now: now), 'demain');
      expect(friendlyDay(DateTime(2026, 12, 19), now: now), 'sam. 19 déc.');
    });
  });
}
