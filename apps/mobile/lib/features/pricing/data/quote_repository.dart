import 'package:supabase_flutter/supabase_flutter.dart';

import '../../catalog/data/catalog_repository.dart';

/// Quantité d'une variante (taille) dans une ligne (M3 : une ligne peut répartir plusieurs tailles).
typedef QuoteLine = ({String variantId, int quantity});

/// Devis calculé par le serveur (lot 6.2, `compute_quote`) : l'application n'additionne rien.
class Quote {
  const Quote({
    required this.ruleSetVersion,
    required this.isSample,
    required this.quantity,
    required this.articlesFcfa,
    required this.setupFcfa,
    required this.discountPercent,
    required this.discountFcfa,
    required this.minimumAdjustmentFcfa,
    required this.totalFcfa,
    required this.unitFcfa,
    this.zones = const [],
    this.quoteId,
    this.expiresAt,
    this.promoSavingsFcfa = 0,
    this.variantUnits = const {},
  });

  factory Quote.fromJson(Map<String, dynamic> j) {
    int i(String k) => (j[k] as num? ?? 0).round();
    final set = j['rule_set'] as Map<String, dynamic>? ?? const {};
    return Quote(
      ruleSetVersion: (set['version_no'] as num? ?? 0).toInt(),
      isSample: set['is_sample'] as bool? ?? false,
      quantity: i('quantity'),
      articlesFcfa: i('articles_fcfa'),
      setupFcfa: i('setup_fcfa'),
      discountPercent: (j['discount_percent'] as num? ?? 0).toDouble(),
      discountFcfa: i('discount_fcfa'),
      minimumAdjustmentFcfa: i('minimum_adjustment_fcfa'),
      totalFcfa: i('total_fcfa'),
      unitFcfa: i('unit_fcfa'),
      zones: [
        for (final z in (j['zones'] as List? ?? const []).cast<Map<String, dynamic>>())
          (zoneCode: z['zone_code'] as String, techniqueCode: z['technique_code'] as String),
      ],
      quoteId: j['quote_id'] as String?,
      expiresAt: j['expires_at'] == null ? null : DateTime.parse(j['expires_at'] as String),
      promoSavingsFcfa: i('promo_savings_fcfa'),
      variantUnits: {
        for (final v in (j['variants'] as List? ?? const []).cast<Map<String, dynamic>>())
          if (v['variant_id'] case final String id)
            id: ((v['unit_base_fcfa'] as num? ?? 0) + (v['unit_print_fcfa'] as num? ?? 0)).round(),
      },
    );
  }

  final int ruleSetVersion;

  /// Grille d'essai (tarifs fictifs) : à signaler partout où le prix s'affiche.
  final bool isSample;
  final int quantity;
  final int articlesFcfa;
  final int setupFcfa;
  final double discountPercent;
  final int discountFcfa;
  final int minimumAdjustmentFcfa;
  final int totalFcfa;
  final int unitFcfa;

  /// Technique retenue par zone imprimée (choisie ou la première prévue, M1).
  final List<({String zoneCode, String techniqueCode})> zones;
  final String? quoteId;
  final DateTime? expiresAt;

  /// Économie due aux promotions de la boutique (lot 7.1).
  final int promoSavingsFcfa;

  /// Prix d'une unité par combinaison couleur · taille (lot FI : réduction de fidélité sur un article).
  final Map<String, int> variantUnits;
}

class QuoteRepository {
  QuoteRepository(this._client);

  final SupabaseClient _client;

  /// Une seule source au plus : création (dernier état synchronisé, aperçu), version figée
  /// de création ou version de modèle ; aucune : article vierge.
  Future<Quote> compute({
    required String productId,
    required List<QuoteLine> lines,
    String? creationId,
    String? creationVersionId,
    String? templateVersionId,
    Map<String, String> techniques = const {},
    bool save = false,
  }) async {
    try {
      final r = await _client.rpc<Map<String, dynamic>>(
        'compute_quote',
        params: {
          'p_product_id': productId,
          'p_lines': [
            for (final l in lines) {'variant_id': l.variantId, 'quantity': l.quantity},
          ],
          'p_creation_id': creationId,
          'p_creation_version_id': creationVersionId,
          'p_template_version_id': templateVersionId,
          'p_techniques': techniques,
          'p_save': save,
        },
      );
      return Quote.fromJson(r);
    } on PostgrestException catch (e) {
      // Messages métier du serveur (prix indisponibles, variante, quantité minimale…).
      if (const {'22023', 'P0002', '55000'}.contains(e.code)) throw CatalogFailure(e.message);
      throw mapCatalogError(e);
    } catch (e) {
      if (e is CatalogFailure) rethrow;
      throw mapCatalogError(e);
    }
  }
}
