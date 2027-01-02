import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:burkibuy/core/supabase/providers.dart';
import 'package:burkibuy/design_system/components/mm_toast.dart';
import 'package:burkibuy/features/catalog/data/catalog_repository.dart';
import 'package:burkibuy/features/orders/data/orders_repository.dart';
import 'package:burkibuy/features/orders/presentation/checkout_page.dart';
import 'package:burkibuy/features/orders/presentation/order_detail_page.dart';
import 'package:burkibuy/features/reviews/data/reviews_repository.dart';
import 'package:burkibuy/features/reviews/presentation/admin_reviews_page.dart';
import 'package:burkibuy/features/reviews/presentation/product_reviews_section.dart';
import 'package:burkibuy/features/reviews/presentation/review_widgets.dart';

class _Orders extends Mock implements OrdersRepository {}

class _Reviews extends Mock implements ReviewsRepository {}

/// get_order d'une commande livrée (forme du test pgTAP 20).
Map<String, dynamic> _order({Map<String, dynamic>? review, bool canReview = true}) => {
  'id': 'o1',
  'number': 'BB-000001',
  'status': 'delivered',
  'fulfillment': 'pickup',
  'address': null,
  'contact_phone': '+22670000001',
  'note': null,
  'items_total_fcfa': 5000,
  'delivery_fee_fcfa': 0,
  'total_fcfa': 5000,
  'is_sample_pricing': false,
  'created_at': '2026-12-15T09:30:00Z',
  'pickup_place': null,
  'can_cancel': false,
  'can_request_change': false,
  'items': [
    {
      'id': 'i1',
      'position': 1,
      'product_id': 'p1',
      'product_name': 'T-shirt Burkina',
      'title': 'T-shirt Burkina',
      'quantity': 1,
      'total_fcfa': 5000,
      'techniques': null,
      'creation_version_id': null,
      'template_version_id': null,
      'version_no': null,
      'newer_version_no': null,
      'lines': [
        {'size': 'M', 'color_name': 'Noir', 'quantity': 1},
      ],
      'can_review': canReview,
      'review': review,
    },
  ],
  'events': [
    {'to_status': 'delivered', 'comment': null, 'created_at': '2026-12-16T09:30:00Z'},
  ],
  'change_requests': const <Map<String, dynamic>>[],
};

void main() {
  late _Orders orders;
  late _Reviews reviews;
  setUp(() {
    orders = _Orders();
    reviews = _Reviews();
    when(orders.myOrders).thenAnswer((_) async => const []);
    when(
      () => reviews.submit(
        any(),
        rating: any(named: 'rating'),
        comment: any(named: 'comment'),
      ),
    ).thenAnswer((_) async => 'rv1');
    when(() => reviews.delete(any())).thenAnswer((_) async {});
    when(() => reviews.myPhotos(any())).thenAnswer((_) async => const []);
    when(reviews.summaries).thenAnswer((_) async => const {});
    when(() => reviews.forProduct(any())).thenAnswer((_) async => const ProductReviews(count: 0, items: []));
  });
  tearDown(MmToast.hide);

  testWidgets('fiche article : réponse signée par la boutique, et le vendeur répond à un avis', (tester) async {
    ProductReviews list(String? reply, String? by) => ProductReviews.fromJson({
      'average': 3,
      'count': 1,
      'distribution': {'3': 1},
      'items': [
        {
          'id': 'r1',
          'rating': 3,
          'comment': 'Taille un peu grande',
          'created_at': '2026-12-15T10:00:00Z',
          'author': 'Awa Z.',
          'reply': reply,
          'reply_by': by,
        },
      ],
    });
    var current = list(null, null);
    when(() => reviews.forProduct('p1')).thenAnswer((_) async => current);
    when(() => reviews.sellerReply('r1', any())).thenAnswer((i) async {
      current = list(i.positionalArguments[1] as String, 'Awa Mode');
    });
    tester.view.physicalSize = const Size(780, 2400);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    Future<void> show({required bool canReply}) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [reviewsRepositoryProvider.overrideWithValue(reviews)],
          child: MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(
                child: ProductReviewsSection(productId: 'p1', canReply: canReply),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    await show(canReply: false);
    expect(find.text('Répondre'), findsNothing, reason: 'un client ne répond pas');
    await show(canReply: true);
    await tester.tap(find.byKey(const ValueKey('seller-reply-r1')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('seller-reply-text')), 'Merci, nous échangeons la taille.');
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('seller-reply-send')));
    await tester.pumpAndSettle();
    verify(() => reviews.sellerReply('r1', 'Merci, nous échangeons la taille.')).called(1);
    expect(find.text('Réponse de la boutique Awa Mode'), findsOneWidget);
    expect(find.text('Réponse de BurkiBuy'), findsNothing);
    expect(find.text('Modifier ma réponse'), findsOneWidget);
  });

  test('lecture de product_reviews_list : moyenne, répartition, auteur', () {
    final r = ProductReviews.fromJson({
      'average': 4.5,
      'count': 2,
      'distribution': {'5': 1, '4': 1, '3': 0, '2': 0, '1': 0},
      'items': [
        {
          'id': 'r1',
          'rating': 5,
          'comment': 'Top',
          'created_at': '2026-12-15T10:00:00Z',
          'author': 'Awa Z.',
          'variant': 'M · Noir',
        },
      ],
    });
    expect(r.average, 4.5);
    expect(r.distribution[5], 1);
    expect(r.items.single.author, 'Awa Z.');
    expect(ProductReviews.fromJson(null).count, 0);
    expect(formatAverage(4.25), '4,3');
  });

  Future<void> pumpOrder(WidgetTester tester, Map<String, dynamic> json) async {
    when(() => orders.detail('o1')).thenAnswer((_) async => OrderDetail.fromJson(json));
    tester.view.physicalSize = const Size(1080, 3600);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ordersRepositoryProvider.overrideWithValue(orders),
          reviewsRepositoryProvider.overrideWithValue(reviews),
          supportWhatsappProvider.overrideWith((ref) async => null),
        ],
        child: const MaterialApp(home: OrderDetailPage(orderId: 'o1')),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('avis anonyme : la case explique ce qui s’affiche et part avec l’avis (B88)', (tester) async {
    when(
      () => reviews.submit(
        any(),
        rating: any(named: 'rating'),
        comment: any(named: 'comment'),
        anonymous: any(named: 'anonymous'),
      ),
    ).thenAnswer((_) async => 'rv1');
    await pumpOrder(tester, _order());
    await tester.tap(find.text('Donner mon avis'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Votre photo, votre prénom'), findsOneWidget);
    await tester.tap(find.byTooltip('5 étoiles'));
    await tester.pump();
    await tester.ensureVisible(find.byKey(const ValueKey('review-anonymous')));
    await tester.tap(find.byKey(const ValueKey('review-anonymous')));
    await tester.pump();
    expect(find.textContaining('Vos initiales remplacent votre photo'), findsOneWidget);
    await tester.ensureVisible(find.text('Publier mon avis'));
    await tester.tap(find.text('Publier mon avis'));
    await tester.pumpAndSettle();
    verify(() => reviews.submit('i1', rating: 5, comment: null, anonymous: true)).called(1);
  });

  testWidgets('article reçu : donner son avis (note obligatoire, commentaire facultatif)', (tester) async {
    await pumpOrder(tester, _order());
    await tester.tap(find.text('Donner mon avis'));
    await tester.pumpAndSettle();
    expect(find.text('Touchez une étoile'), findsOneWidget);
    await tester.tap(find.text('Publier mon avis'));
    await tester.pumpAndSettle();
    verifyNever(
      () => reviews.submit(
        any(),
        rating: any(named: 'rating'),
        comment: any(named: 'comment'),
      ),
    );
    await tester.tap(find.byTooltip('4 étoiles'));
    await tester.pump();
    expect(find.text('Bien'), findsOneWidget);
    await tester.enterText(find.byType(TextField).last, '  Bonne qualité  ');
    await tester.tap(find.text('Publier mon avis'));
    await tester.pumpAndSettle();
    verify(() => reviews.submit('i1', rating: 4, comment: 'Bonne qualité')).called(1);
    expect(find.text('Merci pour votre avis.'), findsOneWidget);
  });

  testWidgets('commande non reçue : pas de bouton d’avis', (tester) async {
    await pumpOrder(tester, _order(canReview: false));
    expect(find.text('Donner mon avis'), findsNothing);
  });

  testWidgets('avis existant : affiché, motif de masquage visible, retrait possible', (tester) async {
    await pumpOrder(
      tester,
      _order(
        review: {'id': 'r1', 'rating': 3, 'comment': 'Taille petite', 'status': 'hidden', 'hidden_reason': 'Doublon'},
      ),
    );
    expect(find.text('« Taille petite »'), findsOneWidget);
    expect(find.text('Avis masqué par BurkiBuy : Doublon'), findsOneWidget);
    await tester.tap(find.text('Modifier'));
    await tester.pumpAndSettle();
    expect(find.text('Modifier mon avis'), findsOneWidget);
    expect(find.text('Correct'), findsOneWidget);
    await tester.tap(find.text('Retirer mon avis'));
    await tester.pumpAndSettle();
    verify(() => reviews.delete('r1')).called(1);
  });

  testWidgets('fiche article : moyenne, répartition et derniers avis', (tester) async {
    when(() => reviews.forProduct('p1')).thenAnswer(
      (_) async => ProductReviews.fromJson({
        'average': 4.5,
        'count': 2,
        'distribution': {'5': 1, '4': 1},
        'items': [
          {
            'id': 'r1',
            'rating': 5,
            'comment': 'Top',
            'created_at': '2026-12-15T10:00:00Z',
            'author': 'Awa Z.',
            'variant': 'M · Noir',
            'reply': 'Merci Awa, à bientôt !',
            'replied_at': '2026-12-16T10:00:00Z',
          },
          {'id': 'r2', 'rating': 4, 'comment': null, 'created_at': '2026-12-14T10:00:00Z', 'author': 'Client BurkiBuy'},
        ],
      }),
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [reviewsRepositoryProvider.overrideWithValue(reviews)],
        child: const MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(child: ProductReviewsSection(productId: 'p1')),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('4,5'), findsOneWidget);
    expect(find.text('2 avis'), findsOneWidget);
    expect(find.text('Awa Z.'), findsOneWidget);
    expect(find.text('Article acheté : M · Noir'), findsOneWidget);
    expect(find.text('Top'), findsOneWidget);
    // Heure partout (correction du 19/12/2026).
    expect(find.text('15/12/2026 à 10:00'), findsOneWidget);
    // P2-A : réponse de la boutique sous l'avis.
    expect(find.byKey(const ValueKey('review-reply-r1')), findsOneWidget);
    expect(find.text('Réponse de BurkiBuy'), findsOneWidget);
    expect(find.text('Merci Awa, à bientôt !'), findsOneWidget);
    expect(find.byKey(const ValueKey('review-reply-r2')), findsNothing);
  });

  testWidgets('fiche article sans avis', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [reviewsRepositoryProvider.overrideWithValue(reviews)],
        child: const MaterialApp(
          home: Scaffold(body: ProductReviewsSection(productId: 'p1')),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('Aucun avis pour le moment'), findsOneWidget);
  });

  testWidgets('badge de note des cartes', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: RatingBadge(summary: (average: 4.25, count: 12))),
      ),
    );
    expect(find.text('4,3 (12)'), findsOneWidget);
  });

  group('modération (admin Android)', () {
    final review = AdminReview(
      id: 'r1',
      rating: 2,
      comment: 'Propos déplacé',
      status: 'visible',
      productName: 'T-shirt Burkina',
      author: 'Awa Z.',
      orderNumber: 'BB-000001',
      createdAt: _date,
      customer: {
        'id': 'u1',
        'name': 'Awa Zongo',
        'city': 'Ouagadougou',
        'whatsapp': '+22670000001',
        'stats': {'orders_count': 4, 'ordered_fcfa': 38500},
        'reviews_count': 3,
      },
      order: {
        'id': 'o1',
        'number': 'BB-000001',
        'status': 'closed',
        'fulfillment': 'delivery',
        'city': 'Ouagadougou',
        'total_fcfa': 10000,
        'paid_fcfa': 10000,
        'pay_method': 'orange_money',
        'articles': 2,
        'created_at': '2026-12-14T10:00:00Z',
      },
    );

    Future<void> pumpAdmin(WidgetTester tester, Set<String> perms) async {
      when(() => reviews.adminList(status: any(named: 'status'))).thenAnswer((_) async => [review]);
      when(() => reviews.adminStats()).thenAnswer(
        (_) async => (
          total: 29,
          average: 4.4,
          visible: 27,
          hidden: 2,
          week: 5,
          low: 2,
          byRating: {1: 1, 2: 1, 3: 2, 4: 7, 5: 18},
          withPhotos: 0,
          hiddenPhotos: 0,
        ),
      );
      when(
        () => reviews.setVisibility(
          any(),
          visible: any(named: 'visible'),
          reason: any(named: 'reason'),
        ),
      ).thenAnswer((_) async {});
      when(() => reviews.reply(any(), any())).thenAnswer((_) async {});
      await tester.binding.setSurfaceSize(const Size(800, 760));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            reviewsRepositoryProvider.overrideWithValue(reviews),
            myPermissionsProvider.overrideWith((ref) async => perms),
          ],
          child: const MaterialApp(home: AdminReviewsPage()),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('sans catalog.manage : page fermée', (tester) async {
      await pumpAdmin(tester, {'orders.read'});
      expect(find.textContaining('permission catalogue'), findsOneWidget);
      verifyNever(() => reviews.adminList(status: any(named: 'status')));
    });

    testWidgets('P2-A : répondre publiquement, filtres Sans réponse / Avec réponse', (tester) async {
      await pumpAdmin(tester, {'catalog.manage'});
      await tester.ensureVisible(find.byKey(const ValueKey('reply-open-r1')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('reply-open-r1')));
      await tester.pumpAndSettle();
      expect(find.text('Répondre publiquement'), findsOneWidget);
      await tester.enterText(find.byKey(const ValueKey('reply-field-r1')), 'Merci Awa, nous corrigeons.');
      await tester.pump();
      expect(find.textContaining('Awa est prévenu'), findsOneWidget);
      await tester.ensureVisible(find.byKey(const ValueKey('reply-publish-r1')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('reply-publish-r1')));
      await tester.pumpAndSettle();
      verify(() => reviews.reply('r1', 'Merci Awa, nous corrigeons.')).called(1);
      expect(find.text('Réponse publiée sous l’avis.'), findsOneWidget);
      await tester.tap(find.text('Sans réponse'));
      await tester.pumpAndSettle();
      verify(() => reviews.adminList(status: 'unanswered')).called(1);
      await tester.tap(find.text('Avec réponse'));
      await tester.pumpAndSettle();
      verify(() => reviews.adminList(status: 'answered')).called(1);
    });

    testWidgets('P2-A : réponse existante affichée, modifiable et supprimable', (tester) async {
      when(() => reviews.adminList(status: any(named: 'status'))).thenAnswer(
        (_) async => [
          AdminReview(
            id: 'r9',
            rating: 5,
            comment: 'Parfait',
            status: 'visible',
            productName: 'T-shirt Burkina',
            author: 'Issa K.',
            orderNumber: 'BB-000002',
            createdAt: _date,
            reply: 'Merci Issa !',
            repliedAt: _date,
          ),
        ],
      );
      when(() => reviews.adminStats()).thenAnswer(
        (_) async => (
          total: 1,
          average: 5.0,
          visible: 1,
          hidden: 0,
          week: 1,
          low: 0,
          byRating: {5: 1},
          withPhotos: 0,
          hiddenPhotos: 0,
        ),
      );
      when(() => reviews.reply(any(), any())).thenAnswer((_) async {});
      await tester.binding.setSurfaceSize(const Size(800, 760));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            reviewsRepositoryProvider.overrideWithValue(reviews),
            myPermissionsProvider.overrideWith((ref) async => {'catalog.manage'}),
          ],
          child: const MaterialApp(home: AdminReviewsPage()),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('Réponse de BurkiBuy', findRichText: true), findsOneWidget);
      expect(find.text('Merci Issa !'), findsOneWidget);
      expect(find.byKey(const ValueKey('reply-open-r9')), findsNothing);
      await tester.tap(find.byKey(const ValueKey('reply-edit-r9')));
      await tester.pumpAndSettle();
      expect(find.textContaining('est prévenu'), findsNothing);
      await tester.enterText(find.byKey(const ValueKey('reply-field-r9')), 'Merci beaucoup Issa !');
      await tester.pump();
      await tester.ensureVisible(find.byKey(const ValueKey('reply-publish-r9')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('reply-publish-r9')));
      await tester.pumpAndSettle();
      verify(() => reviews.reply('r9', 'Merci beaucoup Issa !')).called(1);
      await tester.ensureVisible(find.byKey(const ValueKey('reply-delete-r9')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('reply-delete-r9')));
      await tester.pumpAndSettle();
      await tester.tap(find.descendant(of: find.byType(AlertDialog), matching: find.text('Supprimer')));
      await tester.pumpAndSettle();
      verify(() => reviews.reply('r9', '')).called(1);
      expect(find.text('Réponse supprimée.'), findsOneWidget);
    });

    testWidgets('masquer avec un motif', (tester) async {
      await pumpAdmin(tester, {'catalog.manage'});
      expect(find.text('Propos déplacé'), findsOneWidget);
      expect(find.text('Awa Z.'), findsOneWidget);
      expect(find.text('BB-000001'), findsOneWidget);
      await tester.tap(find.byTooltip('Masquer'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).last, 'Hors sujet');
      await tester.pump();
      await tester.tap(find.descendant(of: find.byType(AlertDialog), matching: find.text('Masquer')));
      await tester.pumpAndSettle();
      verify(() => reviews.setVisibility('r1', visible: false, reason: 'Hors sujet')).called(1);
      expect(find.text('Avis masqué.'), findsOneWidget);
    });

    testWidgets('statistiques ; le client et la commande s\'ouvrent sous l\'avis, une zone à la fois', (tester) async {
      await pumpAdmin(tester, {'catalog.manage', 'customers.read', 'orders.read'});
      expect(find.byKey(const ValueKey('reviews-average')), findsOneWidget);
      expect(find.text('4,4'), findsOneWidget);
      expect(find.text('Tous 29'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('review-author-r1')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('panel-customer')), findsOneWidget);
      expect(find.text('Awa Zongo'), findsOneWidget);
      expect(find.text('Fiche client'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('review-order-r1')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('panel-customer')), findsNothing);
      expect(find.byKey(const ValueKey('panel-order')), findsOneWidget);
      expect(find.textContaining('payée Orange Money'), findsOneWidget);
      await tester.ensureVisible(find.byTooltip('Fermer'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Fermer'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('panel-order')), findsNothing);
    });

    testWidgets('erreur serveur affichée', (tester) async {
      await pumpAdmin(tester, {'catalog.manage'});
      when(
        () => reviews.setVisibility(
          any(),
          visible: any(named: 'visible'),
          reason: any(named: 'reason'),
        ),
      ).thenThrow(const CatalogFailure('Avis introuvable.'));
      await tester.tap(find.byTooltip('Masquer'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).last, 'x');
      await tester.pump();
      await tester.tap(find.descendant(of: find.byType(AlertDialog), matching: find.text('Masquer')));
      await tester.pumpAndSettle();
      expect(find.text('Avis introuvable.'), findsOneWidget);
    });
  });
}

final _date = DateTime.utc(2026, 12, 15);
