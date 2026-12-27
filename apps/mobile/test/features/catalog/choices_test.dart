import 'package:burkibuy/design_system/theme.dart';
import 'package:burkibuy/features/catalog/data/catalog_repository.dart';
import 'package:burkibuy/features/catalog/domain/catalog_helpers.dart';
import 'package:burkibuy/features/catalog/domain/shop_models.dart';
import 'package:burkibuy/features/catalog/presentation/admin/catalog_admin_providers.dart';
import 'package:burkibuy/features/catalog/presentation/admin/category_template_page.dart';
import 'package:burkibuy/features/catalog/presentation/shop/choice_picker.dart';
import 'package:burkibuy/features/pricing/data/pricing_repository.dart' show fcfa;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';

class _Repo extends Mock implements CatalogRepository {}

Map<String, dynamic> _v(String id, String storage, String ram, int? price, {bool on = true}) => {
  'id': id,
  'sku': id.toUpperCase(),
  'availability': on ? 'available' : 'unavailable',
  'position': int.parse(id.substring(1)),
  'price_fcfa': price,
  'label': '$storage · $ram · Noir',
  'options': [
    {'name': 'Stockage', 'value': storage},
    {'name': 'RAM', 'value': ram},
    {'name': 'Couleur', 'value': 'Noir', 'color': true, 'hex': '#111827'},
  ],
};

final _s22 = ShopProduct.fromJson({
  'id': 'p-s22',
  'slug': 's22',
  'name': 'Samsung Galaxy S22 Ultra',
  'price_fcfa': 250000,
  'choices': [
    {
      'name': 'Stockage',
      'price': true,
      'values': [
        {'value': '256 Go'},
        {'value': '512 Go'},
      ],
    },
    {
      'name': 'RAM',
      'price': true,
      'values': [
        {'value': '8 Go'},
        {'value': '12 Go'},
      ],
    },
    {
      'name': 'Couleur',
      'color': true,
      'values': [
        {'value': 'Noir', 'hex': '#111827'},
      ],
    },
  ],
  'features': [
    {'name': 'État', 'value': 'Neuf'},
    {'name': 'Garantie', 'value': '12 mois'},
  ],
  'product_variants': [
    _v('v1', '256 Go', '8 Go', null, on: false),
    _v('v2', '256 Go', '12 Go', null),
    _v('v3', '512 Go', '8 Go', 300000),
    _v('v4', '512 Go', '12 Go', 340000),
  ],
});

void main() {
  group('Choix du client (B72)', () {
    test('combinaisons, disponibilité et prix selon les valeurs choisies', () {
      expect([for (final c in _s22.choiceList) c.name], ['Stockage', 'RAM', 'Couleur']);
      final sel = defaultChoices(_s22, const {});
      expect(sel, {'couleur': 'Noir'}, reason: 'couleur unique prise d’office');
      expect(missingChoice(_s22, sel)?.name, 'Stockage');
      expect(_s22.choiceAvailable('RAM', '8 Go', {'stockage': '256 Go'}), isFalse);
      expect(_s22.choicePrice('RAM', '12 Go', {'stockage': '512 Go'}, DateTime(2026))?.current, 340000);
      expect(_s22.variantForChoices({'stockage': '512 Go', 'ram': '8 Go', 'couleur': 'Noir'})?.id, 'v3');
      // 256 Go + 8 Go indisponible : la RAM passe à la première valeur disponible.
      final next = pickChoice(
        _s22,
        {'stockage': '512 Go', 'ram': '8 Go', 'couleur': 'Noir'},
        _s22.choiceList[0],
        '256 Go',
      );
      expect(next, {'stockage': '256 Go', 'couleur': 'Noir', 'ram': '12 Go'});
    });

    test('article d’avant : choix Taille et Couleur déduits', () {
      final p = ShopProduct.fromJson({
        'id': 'p1',
        'slug': 't',
        'name': 'T-shirt',
        'price_fcfa': 5000,
        'product_variants': [
          {'id': 'v1', 'sku': 'A', 'size': 'M', 'color_name': 'Blanc', 'color_hex': '#FFFFFF'},
          {'id': 'v2', 'sku': 'B', 'size': 'L', 'color_name': 'Blanc', 'color_hex': '#FFFFFF'},
        ],
      });
      expect(
        [for (final c in p.choiceList) (c.name, c.color, c.values.length)],
        [('Taille', false, 2), ('Couleur', true, 1)],
      );
      expect(p.variantForChoices({'taille': 'L', 'couleur': 'Blanc'})?.id, 'v2');
      expect(p.sizes, ['M', 'L']);
    });

    testWidgets('fiche : cases avec prix, pastilles et caractéristiques', (tester) async {
      var sel = defaultChoices(_s22, const {});
      await tester.pumpWidget(
        MaterialApp(
          theme: MmTheme.light(),
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, set) => ListView(
                children: [
                  ChoicePicker(product: _s22, selection: sel, onChanged: (n) => set(() => sel = n)),
                  FeatureRows(features: _s22.features, brand: 'Samsung'),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.byKey(const ValueKey('choice-stockage-512 Go')));
      await tester.pumpAndSettle();
      expect(find.text(fcfa(300000)), findsWidgets);
      expect(find.text(fcfa(340000)), findsWidgets);
      await tester.tap(find.byKey(const ValueKey('choice-ram-12 Go')));
      await tester.pumpAndSettle();
      expect(sel, {'couleur': 'Noir', 'stockage': '512 Go', 'ram': '12 Go'});
      expect(find.text('Stockage : 512 Go', findRichText: true), findsOneWidget);
      expect(find.text('Reconditionné'), findsNothing);
      expect(find.text('Neuf'), findsOneWidget);
      expect(find.text('Samsung'), findsOneWidget, reason: 'marque ajoutée aux caractéristiques');
    });

    testWidgets('console : modèle d’un type, ajout d’une caractéristique, enregistrement', (tester) async {
      final repo = _Repo();
      registerFallbackValue(TypeTemplate.empty);
      when(() => repo.categoryTemplate('c-phone')).thenAnswer(
        (_) async => const TypeTemplate(
          choices: [
            ProductChoice(name: 'Stockage', price: true, values: [ChoiceValue('256 Go'), ChoiceValue('512 Go')]),
          ],
          features: [
            TemplateFeature(name: 'État', list: true, required: true, values: ['Neuf', 'Occasion']),
          ],
        ),
      );
      when(() => repo.saveCategoryTemplate(any(), any()))
          .thenAnswer((i) async => i.positionalArguments[1] as TypeTemplate);
      await tester.binding.setSurfaceSize(const Size(390, 1600));
      await tester.pumpWidget(
        ProviderScope(
          overrides: [catalogRepositoryProvider.overrideWithValue(repo)],
          child: MaterialApp(
            theme: MmTheme.light(),
            home: const CategoryTemplatePage(
              category: CatalogCategory(
                id: 'c-phone',
                slug: 'smartphones',
                name: 'Smartphones',
                status: PublicationStatus.published,
                parentId: 'c-tel',
              ),
              parentName: 'Téléphone et électronique',
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Liste : 256 Go, 512 Go'), findsOneWidget);
      expect(find.text('Change le prix'), findsOneWidget);
      expect(find.text('Obligatoire'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('tpl-add-feature')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const ValueKey('tpl-feature-name')), 'Garantie');
      await tester.tap(find.text('Valider'));
      await tester.pumpAndSettle();
      expect(find.text('Texte libre'), findsOneWidget);
      await tester.tap(find.text('Enregistrer'));
      await tester.pumpAndSettle();
      final saved = verify(() => repo.saveCategoryTemplate('c-phone', captureAny())).captured.single as TypeTemplate;
      expect(
        [for (final f in saved.features) (f.name, f.list, f.required)],
        [('État', true, true), ('Garantie', false, false)],
      );
      expect(find.text('Modèle enregistré'), findsOneWidget);
    });
  });
}
