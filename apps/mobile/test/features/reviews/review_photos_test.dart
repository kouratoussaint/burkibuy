import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:burkibuy/core/supabase/providers.dart';
import 'package:burkibuy/design_system/components/mm_toast.dart';
import 'package:burkibuy/features/orders/data/orders_repository.dart';
import 'package:burkibuy/features/orders/presentation/order_detail_page.dart';
import 'package:burkibuy/features/reviews/data/reviews_repository.dart';
import 'package:burkibuy/features/reviews/presentation/admin_reviews_page.dart';
import 'package:burkibuy/features/reviews/presentation/product_reviews_section.dart';
import 'package:burkibuy/features/reviews/presentation/review_photos_widgets.dart';
import 'package:burkibuy/features/reviews/presentation/review_widgets.dart';

/// Photos dans les avis (R2) : lecture, bande et filtre de la fiche, envoi depuis l'avis, modération d'une photo.

class _Reviews extends Mock implements ReviewsRepository {}

/// Image PNG de 1 × 1 pixel (décodable dans les tests).
final _png = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==',
);

/// Les liens signés ne se résolvent pas dans les tests : la vignette reste vide, sans appel réseau.
final _noUrl = reviewPhotoUrlProvider.overrideWith((ref, path) => Completer<String>().future);

Map<String, dynamic> _photo(String id, String path, {String status = 'visible', String? reason}) => {
  'id': id,
  'path': path,
  'status': status,
  'hidden_reason': reason,
};

void main() {
  late _Reviews reviews;
  setUpAll(() {
    registerFallbackValue(Uint8List(0));
    registerFallbackValue(<String>[]);
  });
  setUp(() => reviews = _Reviews());
  tearDown(MmToast.hide);

  test('lecture : photos des avis, avis avec photos et bande des clients', () {
    final r = ProductReviews.fromJson({
      'average': 5,
      'count': 1,
      'with_photos': 1,
      'photos_count': 2,
      'distribution': {'5': 1},
      'photos': [
        {
          'id': 'ph1',
          'path': 'u1/a.jpg',
          'review_id': 'r1',
          'rating': 5,
          'author': 'Awa Z.',
          'created_at': '2026-12-18T10:00:00Z',
          'comment': 'Top',
          'variant': 'M · Noir',
        },
      ],
      'items': [
        {
          'id': 'r1',
          'rating': 5,
          'created_at': '2026-12-18T10:00:00Z',
          'author': 'Awa Z.',
          'photos': [_photo('ph1', 'u1/a.jpg'), _photo('ph2', 'u1/b.jpg')],
        },
      ],
    });
    expect(r.withPhotos, 1);
    expect(r.photosCount, 2);
    expect(r.strip.single.review.author, 'Awa Z.');
    expect(r.strip.single.photo.path, 'u1/a.jpg');
    expect(r.items.single.photos.map((p) => p.id), ['ph1', 'ph2']);
    final admin = AdminReview.fromJson({
      'id': 'r1',
      'rating': 5,
      'status': 'visible',
      'product_name': 'T-shirt',
      'author': 'Awa Z.',
      'order_number': 'BB-000001',
      'created_at': '2026-12-18T10:00:00Z',
      'photos': [_photo('ph1', 'u1/a.jpg', status: 'hidden', reason: 'Visage')],
    });
    expect(admin.photos.single.hidden, isTrue);
    expect(admin.photos.single.hiddenReason, 'Visage');
  });

  testWidgets('fiche article : bande « Photos des clients » (+N) et filtre « Avec photos »', (tester) async {
    Map<String, dynamic> strip(int i) => {
      'id': 'ph$i',
      'path': 'u1/$i.jpg',
      'review_id': 'r1',
      'rating': 5,
      'author': 'Awa Z.',
      'created_at': '2026-12-18T10:00:00Z',
    };
    when(() => reviews.forProduct('p1')).thenAnswer(
      (_) async => ProductReviews.fromJson({
        'average': 4.5,
        'count': 2,
        'with_photos': 1,
        'photos_count': 6,
        'distribution': {'5': 1, '4': 1},
        'photos': [for (var i = 0; i < 6; i++) strip(i)],
        'items': [
          {
            'id': 'r1',
            'rating': 5,
            'comment': 'Avec photos',
            'created_at': '2026-12-18T10:00:00Z',
            'author': 'Awa Z.',
            'photos': [_photo('ph0', 'u1/0.jpg'), _photo('ph1', 'u1/1.jpg')],
          },
          {'id': 'r2', 'rating': 4, 'comment': 'Sans photo', 'created_at': '2026-12-17T10:00:00Z', 'author': 'Issa S.'},
        ],
      }),
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [reviewsRepositoryProvider.overrideWithValue(reviews), _noUrl],
        child: const MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(child: ProductReviewsSection(productId: 'p1')),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Photos des clients'), findsOneWidget);
    expect(find.byKey(const ValueKey('review-strip-2')), findsOneWidget);
    expect(find.byKey(const ValueKey('review-strip-3')), findsNothing);
    expect(find.text('+3'), findsOneWidget);
    expect(find.byKey(const ValueKey('review-r1-photo-1')), findsOneWidget);
    expect(find.text('Sans photo'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('review-filter-photos')));
    await tester.pumpAndSettle();
    expect(find.text('Avec photos'), findsOneWidget);
    expect(find.text('Sans photo'), findsNothing);
    // Visionneuse : la photo et son avis.
    // (Le lien signé reste en attente : l'indicateur tourne, d'où des pump à durée fixe.)
    await tester.ensureVisible(find.byKey(const ValueKey('review-r1-photo-1')));
    await tester.tap(find.byKey(const ValueKey('review-r1-photo-1')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byKey(const ValueKey('review-viewer-count')), findsOneWidget);
    expect(find.text('2 / 2'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('review-viewer-close')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byKey(const ValueKey('review-viewer-count')), findsNothing);
  });

  testWidgets('avis : ajouter une photo de la galerie, publier, la liste des photos est envoyée', (tester) async {
    final item = OrderDetail.fromJson({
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
          'lines': [
            {'size': 'M', 'color_name': 'Noir', 'quantity': 1},
          ],
          'can_review': true,
          'review': null,
        },
      ],
      'events': const <Map<String, dynamic>>[],
      'change_requests': const <Map<String, dynamic>>[],
    }).items.single;
    when(
      () => reviews.submit(
        any(),
        rating: any(named: 'rating'),
        comment: any(named: 'comment'),
      ),
    ).thenAnswer((_) async => 'rv1');
    when(() => reviews.uploadPhoto(any(), extension: any(named: 'extension'))).thenAnswer((_) async => 'u1/new.png');
    when(() => reviews.setPhotos(any(), any())).thenAnswer((_) async => const []);
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          reviewsRepositoryProvider.overrideWithValue(reviews),
          reviewPhotoPickerProvider.overrideWithValue(({required camera}) async => (bytes: _png, extension: 'png')),
          _noUrl,
        ],
        child: MaterialApp(
          home: Scaffold(body: ReviewSheet(item: item)),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('0 sur 8'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('review-photo-add')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('review-photo-gallery')));
    await tester.pumpAndSettle();
    expect(find.text('1 sur 8'), findsOneWidget);
    expect(find.byKey(const ValueKey('review-photo-new-0')), findsOneWidget);
    await tester.tap(find.byTooltip('5 étoiles'));
    await tester.pump();
    await tester.tap(find.text('Publier mon avis'));
    await tester.pumpAndSettle();
    verify(() => reviews.submit('i1', rating: 5, comment: null)).called(1);
    verify(() => reviews.uploadPhoto(_png, extension: 'png')).called(1);
    verify(() => reviews.setPhotos('rv1', ['u1/new.png'])).called(1);
  });

  testWidgets('console : masquer une seule photo, avec un motif', (tester) async {
    final review = AdminReview.fromJson({
      'id': 'r1',
      'rating': 4,
      'comment': 'Tissu épais',
      'status': 'visible',
      'product_name': 'T-shirt Burkina',
      'author': 'Awa Z.',
      'order_number': 'BB-000001',
      'created_at': '2026-12-18T10:00:00Z',
      'photos': [_photo('ph1', 'u1/a.jpg'), _photo('ph2', 'u1/b.jpg', status: 'hidden', reason: 'Visage visible')],
    });
    when(() => reviews.adminList(status: any(named: 'status'))).thenAnswer((_) async => [review]);
    when(() => reviews.adminStats()).thenAnswer(
      (_) async => (
        total: 1,
        average: 4.0,
        visible: 1,
        hidden: 0,
        week: 1,
        low: 0,
        byRating: {4: 1},
        withPhotos: 1,
        hiddenPhotos: 1,
      ),
    );
    when(
      () => reviews.setPhotoVisibility(
        any(),
        visible: any(named: 'visible'),
        reason: any(named: 'reason'),
      ),
    ).thenAnswer((_) async {});
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          reviewsRepositoryProvider.overrideWithValue(reviews),
          myPermissionsProvider.overrideWith((ref) async => {'catalog.manage'}),
          _noUrl,
        ],
        child: const MaterialApp(home: AdminReviewsPage()),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Avec photos 1'), findsOneWidget);
    expect(find.text('Photo 2 masquée : Visage visible'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('review-photo-toggle-ph1')));
    await tester.pumpAndSettle();
    expect(find.text('Masquer la photo 1'), findsOneWidget);
    await tester.enterText(find.byType(TextField).last, 'Visage visible');
    await tester.pump();
    await tester.tap(find.descendant(of: find.byType(AlertDialog), matching: find.text('Masquer')));
    await tester.pumpAndSettle();
    verify(() => reviews.setPhotoVisibility('ph1', visible: false, reason: 'Visage visible')).called(1);
    expect(find.text('Photo masquée ; le client est prévenu.'), findsOneWidget);
    // Remettre en ligne : sans motif.
    await tester.tap(find.byKey(const ValueKey('review-photo-toggle-ph2')));
    await tester.pumpAndSettle();
    verify(() => reviews.setPhotoVisibility('ph2', visible: true, reason: null)).called(1);
  });
}
