import 'dart:typed_data';

import 'package:burkibuy/design_system/components/mm_pinned_search.dart';
import 'package:burkibuy/design_system/components/mm_toast.dart';
import 'package:burkibuy/features/catalog/data/shop_repository.dart';
import 'package:burkibuy/features/catalog/domain/catalog_helpers.dart';
import 'package:burkibuy/features/catalog/domain/shop_display.dart';
import 'package:burkibuy/features/catalog/domain/shop_models.dart';
import 'package:burkibuy/features/catalog/presentation/shop/image_download.dart';
import 'package:burkibuy/features/catalog/presentation/shop/product_v2_widgets.dart';
import 'package:burkibuy/features/catalog/presentation/shop/shop_providers.dart';
import 'package:burkibuy/features/catalog/presentation/shop/shop_widgets.dart' show catalogImageLoaderProvider;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';

class _Photos extends Mock implements ShopRepository {
  @override
  String publicUrl(String path) => 'https://exemple.test/$path';
}

void main() {
  tearDown(MmToast.hide);

  test('valeurs séparées par un point-virgule : virgule et tiret gardés, sans vide ni doublon', () {
    expect(splitValues('S ; M;L ;; l ; '), ['S', 'M', 'L']);
    expect(splitValues('1,5 L ; USB-C ; Bleu-vert'), ['1,5 L', 'USB-C', 'Bleu-vert']);
    expect(splitValues('  '), isEmpty);
  });

  test('Promo : toutes les promotions, celle qui finit bientôt en premier', () {
    ShopProduct p(String id, {DateTime? end, int day = 1}) => ShopProduct(
      id: id,
      slug: id,
      name: id,
      categoryId: 'c',
      promoEndsAt: end,
      publishedAt: DateTime(2026, 12, day),
    );
    final list = [
      p('sans-fin', day: 3),
      p('tard', end: DateTime(2027, 2)),
      p('sans-fin-recent', day: 9),
      p('bientot', end: DateTime(2027)),
    ]..sort(byPromoEnd);
    expect([for (final x in list) x.id], ['bientot', 'tard', 'sans-fin-recent', 'sans-fin']);
  });

  test('filigrane : nom de la boutique, taille et image gardées', () async {
    expect(watermarkText('FS SHOP'), 'BurkiBuy - FS SHOP');
    expect(watermarkText('BurkiBuy'), 'BurkiBuy');
    expect(watermarkText(null), 'BurkiBuy');
  });

  testWidgets('filigrane : posé au milieu, pas dans les coins', (tester) async {
    await tester.runAsync(() async {
      final src = img.Image(width: 400, height: 300)..clear(img.ColorRgb8(20, 90, 40));
      final out = img.decodeJpg(await watermarkImage(Uint8List.fromList(img.encodePng(src)), 'BurkiBuy - FS SHOP'))!;
      expect((out.width, out.height), (400, 300));
      expect(out.getPixel(5, 5).r, closeTo(20, 12));
      var light = 0;
      for (var x = 100; x < 300; x++) {
        for (var y = 100; y < 200; y++) {
          if (out.getPixel(x, y).r > 120) light++;
        }
      }
      expect(light, greaterThan(200));
    });
  });

  Future<List<(List<String>, String, String)>> gallery(WidgetTester tester, {bool on = true, int saved = 2}) async {
    final calls = <(List<String>, String, String)>[];
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          shopRepositoryProvider.overrideWithValue(_Photos()),
          shopDisplayProvider.overrideWith((ref) async => ShopDisplay(imageDownload: on)),
          catalogImageLoaderProvider.overrideWithValue(
            (url, {required fit, required decodeWidth, required placeholder}) => placeholder,
          ),
          imageDownloaderProvider.overrideWithValue((urls, {required mark, required name}) async {
            calls.add((urls, mark, name));
            return saved;
          }),
        ],
        child: const MaterialApp(
          home: FullScreenGallery(paths: ['a.jpg', 'b.jpg'], initial: 0, title: 'Robe brodée', shop: 'Awa Mode'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return calls;
  }

  testWidgets('plein écran : télécharger cette image ou toutes, avec le nom de la boutique', (tester) async {
    final calls = await gallery(tester);
    await tester.tap(find.byKey(const ValueKey('gallery-download')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('download-all')));
    await tester.pumpAndSettle();
    expect(calls.single.$1, ['https://exemple.test/a.jpg', 'https://exemple.test/b.jpg']);
    expect(calls.single.$2, 'BurkiBuy - Awa Mode');
    expect(calls.single.$3, 'robe-brodee');
    expect(find.text('2 images enregistrées dans la galerie.'), findsOneWidget);
    await tester.pump(const Duration(seconds: 6));
  });

  testWidgets('plein écran : images manquantes dites, bouton absent si coupé dans la console', (tester) async {
    await gallery(tester, saved: 1);
    await tester.tap(find.byKey(const ValueKey('gallery-download')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('download-all')));
    await tester.pumpAndSettle();
    expect(find.textContaining('1 images sur 2'), findsNothing);
    expect(find.textContaining('1 image sur 2'), findsOneWidget);
    await tester.pump(const Duration(seconds: 6));
    await tester.pumpWidget(const SizedBox());
    await gallery(tester, on: false);
    expect(find.byKey(const ValueKey('gallery-download')), findsNothing);
  });

  testWidgets('la recherche reste visible quand la liste défile', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MmPinnedSearch(
            search: const TextField(key: ValueKey('q')),
            child: ListView(children: [for (var i = 0; i < 80; i++) Text('ligne $i')]),
          ),
        ),
      ),
    );
    final before = tester.getTopLeft(find.byKey(const ValueKey('q')));
    await tester.drag(find.byType(ListView), const Offset(0, -600));
    await tester.pump();
    expect(find.text('ligne 0'), findsNothing);
    expect(tester.getTopLeft(find.byKey(const ValueKey('q'))), before);
  });
}
