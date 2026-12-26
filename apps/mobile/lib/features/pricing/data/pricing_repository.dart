import 'package:supabase_flutter/supabase_flutter.dart';

import '../../catalog/data/catalog_repository.dart';

/// Grilles tarifaires versionnées (lot 6.1, ADR-008) : mêmes règles que l'admin Web.
enum RuleKind {
  basePrice('base_price', 'Prix de base de l’article'),
  surface('surface', 'Impression à la surface'),
  zoneFee('zone_fee', 'Forfait par zone imprimée'),
  techniqueSetup('technique_setup', 'Préparation (par technique, une fois par ligne)'),
  contentFee('content_fee', 'Supplément selon le contenu'),
  quantityTier('quantity_tier', 'Remise par quantité'),
  minimumCharge('minimum_charge', 'Montant minimal d’une ligne'),
  delivery('delivery', 'Livraison');

  const RuleKind(this.code, this.label);
  final String code;
  final String label;

  static RuleKind byCode(String code) => values.firstWhere((k) => k.code == code);
}

enum SetStatus {
  draft('Brouillon'),
  active('Active'),
  retired('Retirée');

  const SetStatus(this.label);
  final String label;
}

const elementTypeNames = {'text': 'Texte', 'image': 'Image', 'shape': 'Forme'};
const measureNames = {'zone': 'Zone entière', 'design': 'Boîte englobante de la création'};

class RuleSet {
  const RuleSet({
    required this.id,
    required this.versionNo,
    required this.name,
    required this.isSample,
    required this.status,
    this.effectiveFrom,
    this.notes,
  });

  factory RuleSet.fromJson(Map<String, dynamic> j) => RuleSet(
    id: j['id'] as String,
    versionNo: (j['version_no'] as num).toInt(),
    name: j['name'] as String,
    isSample: j['is_sample'] as bool,
    status: SetStatus.values.byName(j['status'] as String),
    effectiveFrom: j['effective_from'] == null ? null : DateTime.parse(j['effective_from'] as String),
    notes: j['notes'] as String?,
  );

  final String id;
  final int versionNo;
  final String name;
  final bool isSample;
  final SetStatus status;
  final DateTime? effectiveFrom;
  final String? notes;
}

class PricingRule {
  const PricingRule({
    required this.kind,
    this.id,
    this.ruleSetId,
    this.productId,
    this.techniqueCode,
    this.zoneCode,
    this.elementType,
    this.city,
    this.amountFcfa,
    this.rateFcfaPerCm2,
    this.measure,
    this.minQuantity,
    this.discountPercent,
    this.position = 0,
  });

  factory PricingRule.fromJson(Map<String, dynamic> j) => PricingRule(
    id: j['id'] as String,
    ruleSetId: j['rule_set_id'] as String,
    kind: RuleKind.byCode(j['kind'] as String),
    productId: j['product_id'] as String?,
    techniqueCode: j['technique_code'] as String?,
    zoneCode: j['zone_code'] as String?,
    elementType: j['element_type'] as String?,
    city: j['city'] as String?,
    amountFcfa: (j['amount_fcfa'] as num?)?.toInt(),
    rateFcfaPerCm2: j['rate_fcfa_per_cm2'] == null ? null : double.parse('${j['rate_fcfa_per_cm2']}'),
    measure: j['measure'] as String?,
    minQuantity: (j['min_quantity'] as num?)?.toInt(),
    discountPercent: j['discount_percent'] == null ? null : double.parse('${j['discount_percent']}'),
    position: (j['position'] as num?)?.toInt() ?? 0,
  );

  final String? id;
  final String? ruleSetId;
  final RuleKind kind;
  final String? productId;
  final String? techniqueCode;
  final String? zoneCode;
  final String? elementType;
  final String? city;
  final int? amountFcfa;
  final double? rateFcfaPerCm2;
  final String? measure;
  final int? minQuantity;
  final double? discountPercent;
  final int position;

  Map<String, dynamic> toRow(String ruleSetId, int position) => {
    'rule_set_id': ruleSetId,
    'kind': kind.code,
    'product_id': productId,
    'technique_code': techniqueCode,
    'zone_code': zoneCode,
    'element_type': elementType,
    'city': city,
    'amount_fcfa': amountFcfa,
    'rate_fcfa_per_cm2': rateFcfaPerCm2,
    'measure': measure,
    'min_quantity': minQuantity,
    'discount_percent': discountPercent,
    'position': position,
  };
}

/// 3 000 → « 3 000 F » (espace fine insécable, comme l'admin Web).
String fcfa(num amount) {
  final s = amount.round().toString();
  final b = StringBuffer();
  for (var i = 0; i < s.length; i++) {
    if (i > 0 && (s.length - i) % 3 == 0 && s[i - 1] != '-') b.write(' ');
    b.write(s[i]);
  }
  return '$b F';
}

String _dec(double v) => (v == v.roundToDouble() ? v.toStringAsFixed(0) : '$v').replaceAll('.', ',');

/// Phrase lisible d'une règle (mêmes libellés que l'admin Web).
String describeRule(
  PricingRule r, {
  Map<String, String> products = const {},
  Map<String, String> techniques = const {},
}) {
  final scope = [
    if (r.productId != null) products[r.productId] ?? 'produit',
    if (r.techniqueCode != null) techniques[r.techniqueCode] ?? r.techniqueCode!,
    if (r.zoneCode != null) 'zone « ${r.zoneCode} »',
  ];
  final where = scope.isEmpty ? ' (tous)' : ' (${scope.join(', ')})';
  final amount = fcfa(r.amountFcfa ?? 0);
  return switch (r.kind) {
    RuleKind.basePrice => '$amount par article$where',
    RuleKind.surface =>
      '${_dec(r.rateFcfaPerCm2 ?? 0)} F par cm² et par article, mesure : '
          '${(measureNames[r.measure] ?? 'zone entière').toLowerCase()}$where',
    RuleKind.zoneFee => '$amount par zone imprimée et par article$where',
    RuleKind.techniqueSetup => '$amount une fois par ligne$where',
    RuleKind.contentFee =>
      '$amount par zone contenant : ${(elementTypeNames[r.elementType] ?? 'texte').toLowerCase()}$where',
    RuleKind.quantityTier => '−${_dec(r.discountPercent ?? 0)} % à partir de ${r.minQuantity} articles',
    RuleKind.minimumCharge => 'Ligne d’au moins $amount$where',
    RuleKind.delivery => '$amount${r.city == null ? ' (par défaut)' : ' (${r.city})'}',
  };
}

class PricingRepository {
  PricingRepository(this._client);

  final SupabaseClient _client;

  Future<T> _guard<T>(Future<T> Function() action) async {
    try {
      return await action();
    } on PostgrestException catch (e) {
      if (e.code == '22023' || e.code == 'P0002') throw CatalogFailure(e.message);
      throw mapCatalogError(e);
    } catch (e) {
      throw mapCatalogError(e);
    }
  }

  Future<List<RuleSet>> ruleSets() => _guard(() async {
    final rows = await _client
        .from('pricing_rule_sets')
        .select('id, version_no, name, is_sample, status, effective_from, notes')
        .order('version_no', ascending: false);
    return rows.map(RuleSet.fromJson).toList();
  });

  Future<List<PricingRule>> rules(String ruleSetId) => _guard(() async {
    final rows = await _client
        .from('pricing_rules')
        .select(
          'id, rule_set_id, kind, product_id, technique_code, zone_code, element_type, city, amount_fcfa, '
          'rate_fcfa_per_cm2, measure, min_quantity, discount_percent, position',
        )
        .eq('rule_set_id', ruleSetId)
        .order('position', ascending: true);
    return rows.map(PricingRule.fromJson).toList();
  });

  Future<String> createDraft(String? from) =>
      _guard(() async => await _client.rpc<String>('create_pricing_draft', params: {'p_from': from}));

  Future<void> publish(String id) =>
      _guard(() async => _client.rpc<dynamic>('publish_pricing_rule_set', params: {'p_id': id}));

  Future<void> updateInfo(String id, {required String name, String? notes, required bool isSample}) => _guard(
    () async =>
        _client.from('pricing_rule_sets').update({'name': name, 'notes': notes, 'is_sample': isSample}).eq('id', id),
  );

  Future<void> deleteDraft(String id) => _guard(() async => _client.from('pricing_rule_sets').delete().eq('id', id));

  Future<void> addRule(String ruleSetId, PricingRule rule, int position) =>
      _guard(() async => _client.from('pricing_rules').insert(rule.toRow(ruleSetId, position)));

  Future<void> deleteRule(String id) => _guard(() async => _client.from('pricing_rules').delete().eq('id', id));
}
