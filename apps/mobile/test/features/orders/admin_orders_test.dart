import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:burkibuy/core/supabase/providers.dart';
import 'package:burkibuy/design_system/components/mm_button.dart';
import 'package:burkibuy/design_system/components/mm_toast.dart';
import 'package:burkibuy/features/orders/data/admin_orders_repository.dart';
import 'package:burkibuy/features/orders/presentation/admin/admin_order_page.dart';
import 'package:burkibuy/features/orders/presentation/admin/admin_orders_page.dart';
import 'package:burkibuy/features/orders/presentation/order_detail_page.dart' show externalLinkLauncherProvider;

class _Repo extends Mock implements AdminOrdersRepository {}

/// Réponse de admin_get_order (forme du test pgTAP 17).
Map<String, dynamic> _detail({
  String status = 'human_review',
  List<Map<String, dynamic>>? transitions,
  List<Map<String, dynamic>> proofs = const [],
}) => {
  'proofs': proofs,
  'can_review_proofs': proofs.isNotEmpty,
  'quick_messages': ['Votre article part en impression, il sera prêt demain matin.'],
  'id': 'o1',
  'number': 'BB-000001',
  'status': status,
  'fulfillment': 'pickup',
  'address': null,
  'contact_phone': '+22670000001',
  'note': null,
  'items_total_fcfa': 6312,
  'delivery_fee_fcfa': 0,
  'total_fcfa': 6312,
  'is_sample_pricing': true,
  'created_at': '2026-12-15T09:30:00Z',
  'pickup_place': null,
  'can_cancel': false,
  'can_request_change': false,
  'items': [
    {
      'id': 'i1',
      'product_name': 'T-shirt',
      'title': 'Maillot BF',
      'quantity': 1,
      'total_fcfa': 6312,
      'techniques': {'poitrine': 'dtf'},
      'creation_version_id': 'cv1',
      'version_no': 1,
      'lines': [
        {'size': 'M', 'color_name': 'Noir', 'quantity': 1},
      ],
    },
  ],
  'events': [
    {'to_status': 'received', 'comment': 'Commande reçue', 'created_at': '2026-12-15T09:30:00Z'},
  ],
  'change_requests': [
    {
      'id': 'r1',
      'message': 'Sans impression finalement.',
      'status': 'pending',
      'price_delta_fcfa': -3312,
      'proposed_version_no': 2,
      'created_at': '2026-12-15T10:00:00Z',
    },
  ],
  'customer': {'name': 'Awa Zongo', 'whatsapp': '+22670000001', 'email': 'awa@test.bf'},
  'notes': [
    {'id': 'n1', 'body': 'Client appelé.', 'created_at': '2026-12-15T10:30:00Z', 'author': 'Issa Koura'},
  ],
  'transitions':
      transitions ??
      [
        {'to_status': 'correction_requested', 'requires_comment': true, 'blocked_reason': null},
        {
          'to_status': 'approved',
          'requires_comment': false,
          'blocked_reason': 'Validation après revue humaine (module de revue, jalon 7).',
        },
        {'to_status': 'cancelled', 'requires_comment': true, 'blocked_reason': null},
      ],
  'can_decide_changes': true,
};

void main() {
  late _Repo repo;
  final opened = <Uri>[];
  setUp(() {
    repo = _Repo();
    opened.clear();
    when(
      () => repo.transition(
        any(),
        from: any(named: 'from'),
        to: any(named: 'to'),
        comment: any(named: 'comment'),
      ),
    ).thenAnswer((_) async {});
    when(
      () => repo.decideChange(
        any(),
        accept: any(named: 'accept'),
        note: any(named: 'note'),
      ),
    ).thenAnswer((_) async {});
    when(() => repo.addNote(any(), any())).thenAnswer((_) async {});
  });
  tearDown(MmToast.hide);

  Future<void> pump(WidgetTester tester, Widget home, {Set<String> perms = const {'orders.read'}}) async {
    tester.view.physicalSize = const Size(1080, 5000);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          adminOrdersRepositoryProvider.overrideWithValue(repo),
          myPermissionsProvider.overrideWith((ref) async => perms),
          externalLinkLauncherProvider.overrideWithValue((uri) async {
            opened.add(uri);
            return true;
          }),
        ],
        child: MaterialApp(home: home),
      ),
    );
    await tester.pumpAndSettle();
  }

  test('libellés équipe', () {
    expect(staffStatusLabel('human_review'), 'Revue humaine');
    expect(transitionActionLabel('cancelled'), 'Annuler la commande');
    expect(transitionActionLabel('ready_for_pickup'), 'Passer à « Prête au retrait »');
  });

  testWidgets('liste : client, montant, demande en attente, filtres et recherche', (tester) async {
    when(
      () => repo.list(
        status: any(named: 'status'),
        search: any(named: 'search'),
        late: any(named: 'late'),
        from: any(named: 'from'),
      ),
    ).thenAnswer(
      (_) async => (
        items: [
          AdminOrderRow.fromJson({
            'id': 'o1',
            'number': 'BB-000001',
            'status': 'received',
            'fulfillment': 'delivery',
            'total_fcfa': 8812,
            'created_at': '2026-12-15T09:30:00Z',
            'articles': 2,
            'customer_name': 'Awa Zongo',
            'pending_change': true,
            'is_sample_pricing': true,
          }),
        ],
        counts: {'received': 1},
        late: 0,
        awaiting: 0,
      ),
    );
    await pump(tester, const AdminOrdersPage());
    expect(find.text('BB-000001'), findsOneWidget);
    expect(find.text('Awa Zongo'), findsOneWidget);
    expect(find.text('Demande de modification en attente'), findsOneWidget);
    expect(find.text('Toutes 1'), findsOneWidget);
    expect(find.text('Attendent le paiement 0'), findsOneWidget);
    await tester.ensureVisible(find.text('À confirmer 1'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('À confirmer 1'));
    await tester.pumpAndSettle();
    verify(() => repo.list(status: 'received', search: '')).called(1);
    await tester.enterText(find.byType(TextField), 'zongo');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    verify(() => repo.list(status: 'received', search: 'zongo')).called(1);
  });

  testWidgets('liste : appui long pour sélectionner, « Imprimer (N) »', (tester) async {
    when(
      () => repo.list(
        status: any(named: 'status'),
        search: any(named: 'search'),
        late: any(named: 'late'),
        from: any(named: 'from'),
      ),
    ).thenAnswer(
      (_) async => (
        items: [
          for (final id in ['o1', 'o2'])
            AdminOrderRow.fromJson({
              'id': id,
              'number': 'BB-00000${id.substring(1)}',
              'status': 'approved',
              'fulfillment': 'delivery',
              'total_fcfa': 8812,
              'created_at': '2026-12-15T09:30:00Z',
              'articles': 1,
              'customer_name': 'Awa Zongo',
              'pending_change': false,
              'is_sample_pricing': false,
            }),
        ],
        counts: {'approved': 2},
        late: 0,
        awaiting: 0,
      ),
    );
    await pump(tester, const AdminOrdersPage());
    expect(find.text('BurkiBuy'), findsOneWidget);
    expect(find.textContaining('2 commandes, '), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('orders-more')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('print-to-prepare')), findsOneWidget);
    await tester.tapAt(const Offset(10, 500));
    await tester.pumpAndSettle();
    await tester.longPress(find.byKey(const ValueKey('admin-order-o1')));
    await tester.pumpAndSettle();
    expect(find.textContaining('1 commande, '), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('admin-order-o2')));
    await tester.pumpAndSettle();
    expect(find.descendant(of: find.byType(AppBar), matching: find.textContaining('2 commandes, ')), findsOneWidget);
    // La barre reste au bas de l'écran : la liste garde sa place.
    expect(tester.getSize(find.byKey(const ValueKey('selection-bar'))).height, lessThan(100));
    await tester.tap(find.byKey(const ValueKey('selection-print')));
    await tester.pumpAndSettle();
    expect(find.text('Imprimer 2 commandes'), findsOneWidget);
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();
    expect(find.text('Commandes'), findsOneWidget);
  });

  testWidgets('liste : réservée à orders.read', (tester) async {
    await pump(tester, const AdminOrdersPage(), perms: const {});
    expect(find.textContaining('Consulter les commandes'), findsOneWidget);
  });

  group('fiche', () {
    setUp(() => when(() => repo.detail('o1')).thenAnswer((_) async => AdminOrderDetail.fromJson(_detail())));

    testWidgets('client, notes, validation bloquée avant la revue humaine', (tester) async {
      await pump(tester, const AdminOrderPage(orderId: 'o1'));
      expect(find.text('Awa Zongo'), findsOneWidget);
      expect(find.text('Client appelé.'), findsOneWidget);
      expect(find.text('Revue humaine'), findsWidgets);
      final approve = tester.widget<MmButton>(find.widgetWithText(MmButton, 'Confirmer la commande'));
      expect(approve.onPressed, isNull);
      expect(find.text('Validation après revue humaine (module de revue, jalon 7).'), findsOneWidget);
      await tester.tap(find.byTooltip('Écrire sur WhatsApp'));
      await tester.pumpAndSettle();
      expect(opened.single.path, '/22670000001');
      await tester.tap(find.byTooltip('Appeler'));
      await tester.pumpAndSettle();
      expect(opened.last.scheme, 'tel');
    });

    testWidgets('lot C1 : commande qui attend le paiement du client, rappel, seule l’annulation reste', (tester) async {
      when(() => repo.detail('o1')).thenAnswer(
        (_) async => AdminOrderDetail.fromJson({
          ..._detail(
            status: 'received',
            transitions: [
              {'to_status': 'approved', 'requires_comment': false, 'blocked_reason': null},
              {'to_status': 'cancelled', 'requires_comment': true, 'blocked_reason': null},
            ],
          ),
          'awaiting_payment': true,
          'can_remind_payment': true,
        }),
      );
      when(() => repo.remindPayment('o1')).thenAnswer((_) async {});
      await pump(tester, const AdminOrderPage(orderId: 'o1'), perms: const {'orders.read', 'orders.manage'});
      expect(find.byKey(const ValueKey('awaiting-payment')), findsOneWidget);
      expect(find.textContaining('En attente du paiement du client'), findsOneWidget);
      expect(find.text('Aucune capture reçue'), findsOneWidget);
      expect(find.widgetWithText(MmButton, 'Confirmer la commande'), findsNothing);
      expect(find.widgetWithText(MmButton, 'Annuler la commande'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('remind-payment')));
      await tester.pumpAndSettle();
      verify(() => repo.remindPayment('o1')).called(1);
      expect(find.text('Rappel envoyé au client.'), findsOneWidget);
    });

    testWidgets('correction demandée avec motif', (tester) async {
      await pump(tester, const AdminOrderPage(orderId: 'o1'));
      await tester.tap(find.text('Demander une correction'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.descendant(of: find.byType(AlertDialog), matching: find.byType(TextField)),
        'Image floue',
      );
      await tester.pump();
      await tester.tap(find.text('Confirmer'));
      await tester.pumpAndSettle();
      verify(() => repo.transition('o1', from: 'human_review', to: 'correction_requested', comment: 'Image floue'))
          .called(1);
    });

    testWidgets('demande refusée avec motif, puis acceptée', (tester) async {
      await pump(tester, const AdminOrderPage(orderId: 'o1'));
      expect(find.textContaining('Version 2 proposée'), findsOneWidget);
      await tester.tap(find.text('Refuser'));
      await tester.pumpAndSettle();
      final refuse = find.descendant(of: find.byType(AlertDialog), matching: find.text('Refuser'));
      expect(tester.widget<TextButton>(find.ancestor(of: refuse, matching: find.byType(TextButton))).onPressed, isNull);
      await tester.enterText(
        find.descendant(of: find.byType(AlertDialog), matching: find.byType(TextField)),
        'Indisponible',
      );
      await tester.pump();
      await tester.tap(refuse);
      await tester.pumpAndSettle();
      verify(() => repo.decideChange('r1', accept: false, note: 'Indisponible')).called(1);
      await tester.tap(find.text('Accepter'));
      await tester.pumpAndSettle();
      verify(() => repo.decideChange('r1', accept: true)).called(1);
    });

    testWidgets('note interne ajoutée', (tester) async {
      await pump(tester, const AdminOrderPage(orderId: 'o1'));
      await tester.enterText(
        find.widgetWithText(TextField, 'Ajouter une note (non visible du client)'),
        'Rappeler demain',
      );
      await tester.tap(find.text('Ajouter la note'));
      await tester.pumpAndSettle();
      verify(() => repo.addNote('o1', 'Rappeler demain')).called(1);
    });
  });
  group('message au client et captures (fiche commande)', () {
    testWidgets('changer d\'étape avec un message rapide : envoyé avec la transition', (tester) async {
      when(() => repo.detail('o1')).thenAnswer(
        (_) async => AdminOrderDetail.fromJson(
          _detail(
            status: 'approved',
            transitions: [
              {'to_status': 'production_preparation', 'requires_comment': false, 'blocked_reason': null},
            ],
          ),
        ),
      );
      await pump(tester, const AdminOrderPage(orderId: 'o1'));
      await tester.tap(find.text(transitionActionLabel('production_preparation')));
      await tester.pumpAndSettle();
      expect(find.text('Aperçu côté client'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('quick-0')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('step-confirm')));
      await tester.pumpAndSettle();
      verify(
        () => repo.transition(
          'o1',
          from: 'approved',
          to: 'production_preparation',
          comment: 'Votre article part en impression, il sera prêt demain matin.',
        ),
      ).called(1);
    });

    testWidgets('sans message : transition simple', (tester) async {
      when(() => repo.detail('o1')).thenAnswer(
        (_) async => AdminOrderDetail.fromJson(
          _detail(
            status: 'approved',
            transitions: [
              {'to_status': 'production_preparation', 'requires_comment': false, 'blocked_reason': null},
            ],
          ),
        ),
      );
      await pump(tester, const AdminOrderPage(orderId: 'o1'));
      await tester.tap(find.text(transitionActionLabel('production_preparation')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('step-confirm')));
      await tester.pumpAndSettle();
      verify(() => repo.transition('o1', from: 'approved', to: 'production_preparation')).called(1);
    });

    testWidgets('capture jointe à la commande : visible, à valider ou refuser', (tester) async {
      when(() => repo.detail('o1')).thenAnswer(
        (_) async => AdminOrderDetail.fromJson(
          _detail(
            proofs: [
              {
                'id': 'p1',
                'method': 'orange_money',
                'amount_fcfa': 6312,
                'status': 'pending',
                'created_at': '2026-12-15T11:00:00Z',
              },
              {
                'id': 'p0',
                'method': 'moov_money',
                'amount_fcfa': 1000,
                'status': 'rejected',
                'reject_reason': 'Capture illisible',
                'created_at': '2026-12-15T10:00:00Z',
                'reviewer': 'Fatim',
              },
            ],
          ),
        ),
      );
      await pump(tester, const AdminOrderPage(orderId: 'o1'));
      expect(find.byKey(const ValueKey('order-proofs')), findsOneWidget);
      expect(find.text('1 à vérifier'), findsOneWidget);
      expect(find.text('Motif : Capture illisible'), findsOneWidget);
      expect(find.byKey(const ValueKey('order-validate-p1')), findsOneWidget);
      expect(find.byKey(const ValueKey('order-reject-p1')), findsOneWidget);
      expect(find.byKey(const ValueKey('order-validate-p0')), findsNothing, reason: 'capture déjà refusée');
    });
  });
}
