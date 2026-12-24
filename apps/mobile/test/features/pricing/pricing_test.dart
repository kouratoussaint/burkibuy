import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:burkibuy/core/supabase/providers.dart';
import 'package:burkibuy/features/catalog/data/catalog_repository.dart' show ProductSummary;
import 'package:burkibuy/features/catalog/presentation/admin/catalog_admin_providers.dart';
import 'package:burkibuy/features/personalization/data/zones_repository.dart';
import 'package:burkibuy/features/personalization/presentation/admin_zones_page.dart' show techniquesProvider;
import 'package:burkibuy/features/pricing/data/pricing_repository.dart';
import 'package:burkibuy/features/pricing/presentation/admin_pricing_page.dart';

class _Repo extends Mock implements PricingRepository {}

const _set = RuleSet(
  id: 's1',
  versionNo: 1,
  name: 'Grille d’essai (tarifs fictifs)',
  isSample: true,
  status: SetStatus.draft,
);
const _rules = [
  PricingRule(id: 'r1', ruleSetId: 's1', kind: RuleKind.basePrice, amountFcfa: 3000),
  PricingRule(id: 'r2', ruleSetId: 's1', kind: RuleKind.surface, rateFcfaPerCm2: 1.5, measure: 'zone'),
  PricingRule(id: 'r3', ruleSetId: 's1', kind: RuleKind.quantityTier, minQuantity: 10, discountPercent: 5),
];

String _plain(String s) => s.replaceAll(' ', ' ');

void main() {
  setUpAll(() => registerFallbackValue(const PricingRule(kind: RuleKind.basePrice)));

  test('libellés et montants (mêmes que l’admin Web)', () {
    expect(_plain(fcfa(1234567)), '1 234 567 FCFA');
    expect(_plain(describeRule(_rules[0])), '3 000 FCFA par article (tous)');
    expect(_plain(describeRule(_rules[1])), '1,5 FCFA par cm² et par article, mesure : zone entière (tous)');
    expect(describeRule(_rules[2]), '−5 % à partir de 10 articles');
    expect(
      describeRule(
        const PricingRule(kind: RuleKind.techniqueSetup, amountFcfa: 1000, techniqueCode: 'dtf'),
        techniques: {'dtf': 'DTF'},
      ).replaceAll(' ', ' '),
      '1 000 FCFA une fois par ligne (DTF)',
    );
    expect(const PricingRule(kind: RuleKind.surface, rateFcfaPerCm2: 2, measure: 'design').toRow('s', 3), {
      'rule_set_id': 's',
      'kind': 'surface',
      'product_id': null,
      'technique_code': null,
      'zone_code': null,
      'element_type': null,
      'city': null,
      'amount_fcfa': null,
      'rate_fcfa_per_cm2': 2.0,
      'measure': 'design',
      'min_quantity': null,
      'discount_percent': null,
      'position': 3,
    });
  });

  group('écran Tarification', () {
    late _Repo repo;
    setUp(() {
      repo = _Repo();
      when(() => repo.ruleSets()).thenAnswer((_) async => [_set]);
      when(() => repo.rules('s1')).thenAnswer((_) async => _rules);
      when(() => repo.publish(any())).thenAnswer((_) async {});
      when(() => repo.addRule(any(), any(), any())).thenAnswer((_) async {});
    });

    Future<void> pump(WidgetTester tester, Set<String> perms) async {
      tester.view.physicalSize = const Size(1080, 4000);
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            pricingRepositoryProvider.overrideWithValue(repo),
            myPermissionsProvider.overrideWith((ref) async => perms),
            adminProductsProvider.overrideWith((ref, _) async => const <ProductSummary>[]),
            techniquesProvider.overrideWith((ref) async => const [Technique(code: 'dtf', name: 'DTF')]),
          ],
          child: const MaterialApp(home: AdminPricingPage()),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('lecture seule : règles lisibles, aucune action, avertissement sans grille publiée', (tester) async {
      await pump(tester, {'pricing.read'});
      expect(find.textContaining('par article (tous)'), findsOneWidget);
      expect(find.textContaining('tarifs fictifs'), findsWidgets);
      expect(find.textContaining('Aucune grille publiée'), findsOneWidget);
      expect(find.text('Ajouter une règle'), findsNothing);
      expect(find.textContaining('Publier'), findsNothing);
      expect(find.byTooltip('Nouvelle version'), findsNothing);
    });

    testWidgets('brouillon : ajout d’une règle de surface puis publication', (tester) async {
      await pump(tester, {'pricing.read', 'pricing.manage', 'pricing.publish'});
      await tester.tap(find.text('Ajouter une règle'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Prix de base de l’article').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Impression à la surface').last);
      await tester.pumpAndSettle();
      await tester.enterText(find.widgetWithText(TextField, 'FCFA par cm²').last, '2');
      await tester.tap(find.text('Ajouter la règle'));
      await tester.pumpAndSettle();
      expect(find.textContaining('surface mesurée'), findsOneWidget, reason: 'mesure obligatoire');
      await tester.tap(find.byWidgetPredicate((w) => w is DropdownButtonFormField<String>).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Boîte englobante de la création').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Ajouter la règle'));
      await tester.pumpAndSettle();
      final rule = verify(() => repo.addRule('s1', captureAny(), 4)).captured.single as PricingRule;
      expect((rule.kind, rule.rateFcfaPerCm2, rule.measure, rule.amountFcfa), (RuleKind.surface, 2.0, 'design', null));

      await tester.tap(find.text('Publier la version 1'));
      await tester.pumpAndSettle();
      verify(() => repo.publish('s1')).called(1);
    });
  });
}
