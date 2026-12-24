import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:burkibuy/features/catalog/data/catalog_repository.dart';
import 'package:burkibuy/features/pricing/data/quote_repository.dart';
import 'package:burkibuy/features/pricing/presentation/quote_widgets.dart';

class _Repo extends Mock implements QuoteRepository {}

/// Réponse du serveur (copie du test pgTAP 12 : 6 M + 6 L, grille d'essai).
final _json = <String, dynamic>{
  'rule_set': {'id': 's', 'version_no': 1, 'name': 'Grille d’essai', 'is_sample': true},
  'product_id': 'p',
  'quantity': 12,
  'variants': [],
  'zones': [
    {
      'zone_id': 'z',
      'zone_code': 'poitrine',
      'technique_code': 'sublimation',
      'element_types': ['image'],
    },
  ],
  'setup': [],
  'articles_fcfa': 63744,
  'setup_fcfa': 1500,
  'discount_percent': 5,
  'discount_fcfa': 3187,
  'minimum_adjustment_fcfa': 0,
  'total_fcfa': 62057,
  'unit_fcfa': 5171,
};

String _plain(String s) => s.replaceAll(' ', ' ');

void main() {
  test('devis lu tel que calculé par le serveur', () {
    final q = Quote.fromJson(_json);
    expect((q.quantity, q.totalFcfa, q.discountFcfa, q.isSample, q.ruleSetVersion), (12, 62057, 3187, true, 1));
    expect(q.zones.single, (zoneCode: 'poitrine', techniqueCode: 'sublimation'));
    expect(q.quoteId, isNull);
  });

  testWidgets('détail : remise, préparation, total et tarifs fictifs signalés', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: QuoteBreakdown(quote: Quote.fromJson(_json))),
      ),
    );
    final texts = tester.widgetList<Text>(find.byType(Text)).map((t) => _plain(t.data ?? '')).toList();
    expect(texts, containsAll(['12 articles', '63 744 FCFA', 'Préparation', 'Remise quantité (−5 %)', '−3 187 FCFA']));
    expect(texts, containsAll(['62 057 FCFA', 'soit environ 5 171 FCFA par article']));
    expect(find.text(sampleTariffMessage), findsOneWidget);
  });

  group('prix estimé dans l’aperçu', () {
    late _Repo repo;
    setUp(() => repo = _Repo());

    Future<void> pump(
      WidgetTester tester, {
      Future<void> Function()? before,
      Future<void> Function(int quantity)? onAdd,
    }) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [quoteRepositoryProvider.overrideWithValue(repo)],
          child: MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(
                child: CreationPriceTile(
                  productId: 'p',
                  variantId: 'v',
                  creationId: 'c',
                  beforeQuote: before,
                  onAdd: onAdd,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('création envoyée puis prix recalculé à chaque quantité', (tester) async {
      var flushed = 0;
      when(
        () => repo.compute(
          productId: any(named: 'productId'),
          lines: any(named: 'lines'),
          creationId: any(named: 'creationId'),
        ),
      ).thenAnswer((_) async => Quote.fromJson(_json));
      await pump(tester, before: () async => flushed++);
      expect(flushed, 1);
      verify(() => repo.compute(productId: 'p', lines: [(variantId: 'v', quantity: 1)], creationId: 'c')).called(1);
      expect(find.textContaining('62'), findsWidgets);

      await tester.tap(find.byTooltip('Augmenter la quantité'));
      await tester.pumpAndSettle();
      verify(() => repo.compute(productId: 'p', lines: [(variantId: 'v', quantity: 2)], creationId: 'c')).called(1);
      expect(flushed, 2);
    });

    testWidgets('message du serveur affiché quand les prix sont indisponibles', (tester) async {
      const msg = 'Les prix ne sont pas encore disponibles : aucune grille tarifaire n’est publiée.';
      when(
        () => repo.compute(
          productId: any(named: 'productId'),
          lines: any(named: 'lines'),
          creationId: any(named: 'creationId'),
        ),
      ).thenThrow(const CatalogFailure(msg));
      await pump(tester);
      expect(find.text(msg), findsOneWidget);
      expect(find.text('Réessayer'), findsOneWidget);
    });

    testWidgets('« Ajouter au panier » avec la quantité choisie', (tester) async {
      when(
        () => repo.compute(
          productId: any(named: 'productId'),
          lines: any(named: 'lines'),
          creationId: any(named: 'creationId'),
        ),
      ).thenAnswer((_) async => Quote.fromJson(_json));
      final added = <int>[];
      await pump(tester, onAdd: (q) async => added.add(q));
      await tester.tap(find.byTooltip('Augmenter la quantité'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Ajouter au panier'));
      await tester.pumpAndSettle();
      expect(added, [2]);
    });
  });
}
