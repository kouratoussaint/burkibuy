import 'package:flutter_test/flutter_test.dart';
import 'package:burkibuy/features/pricing/data/pricing_repository.dart';

const _rules = [
  PricingRule(id: 'r1', ruleSetId: 's1', kind: RuleKind.basePrice, amountFcfa: 3000),
  PricingRule(id: 'r2', ruleSetId: 's1', kind: RuleKind.surface, rateFcfaPerCm2: 1.5, measure: 'zone'),
  PricingRule(id: 'r3', ruleSetId: 's1', kind: RuleKind.quantityTier, minQuantity: 10, discountPercent: 5),
];

String _plain(String s) => s.replaceAll(' ', ' ');

void main() {
  test('libellés et montants (mêmes que l’admin Web)', () {
    expect(_plain(fcfa(1234567)), '1 234 567 F');
    expect(_plain(describeRule(_rules[0])), '3 000 F par article (tous)');
    expect(_plain(describeRule(_rules[1])), '1,5 F par cm² et par article, mesure : zone entière (tous)');
    expect(describeRule(_rules[2]), '−5 % à partir de 10 articles');
    expect(
      describeRule(
        const PricingRule(kind: RuleKind.techniqueSetup, amountFcfa: 1000, techniqueCode: 'dtf'),
        techniques: {'dtf': 'DTF'},
      ).replaceAll(' ', ' '),
      '1 000 F une fois par ligne (DTF)',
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
}
