import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/supabase/providers.dart';
import '../../catalog/data/catalog_repository.dart';

/// Rôles réglables dans « Alertes de l'équipe » (lot 5), dans l'ordre du Web.
const alertRoles = <String, String>{
  'super_admin': 'Administrateur',
  'manager': 'Gérant(e)',
  'caissier': 'Caissier(ère)',
  'livraison': 'Livreur',
};

/// Alertes de l'équipe : mêmes clés que `private.team_alerts`.
const teamAlerts = <String, List<(String, String)>>{
  'Commandes': [
    ('order_new', 'Nouvelle commande de BurkiBuy'),
    ('order_late', 'Commande sans confirmation'),
    ('delivery', 'Livraison à faire'),
    ('return', 'Retour à décider'),
  ],
  'Argent': [('proof', 'Capture à vérifier'), ('payout', 'Retrait demandé'), ('payout_late', 'Retrait en retard')],
  'Place de marché': [
    ('shop_check', 'Boutique à vérifier'),
    ('report', 'Signalement'),
    ('review_low', 'Avis de 1 ou 2 étoiles'),
    ('stock_out', 'Rupture de stock de BurkiBuy'),
  ],
};

typedef CategoryRate = ({String id, String name, int products, num? rate});
typedef CategoryRates = ({num general, bool canEdit, List<CategoryRate> categories});

/// Pages d'ouverture possibles pour un membre de l'équipe.
enum OpeningPage {
  client('Accueil des clients'),
  team('Accueil de l’équipe'),
  orders('Commandes'),
  deliveries('Livraisons'),
  proofs('Captures à vérifier');

  const OpeningPage(this.label);
  final String label;
}

typedef TeamAlert = ({String key, String label, bool on});

class TeamSettings {
  const TeamSettings({required this.opening, required this.roles, required this.alerts, this.digest});

  factory TeamSettings.fromJson(Map<String, dynamic> j) => TeamSettings(
    opening: OpeningPage.values.where((p) => p.name == j['opening']).firstOrNull ?? OpeningPage.client,
    roles: [for (final r in j['roles'] as List? ?? const []) r as String],
    alerts: [
      for (final a in (j['alerts'] as List? ?? const []).cast<Map<String, dynamic>>())
        (key: a['key'] as String, label: a['label'] as String, on: a['on'] as bool? ?? true),
    ],
    digest: switch (j['digest']) {
      final Map<dynamic, dynamic> d => (hour: (d['hour'] as num).toInt(), on: d['on'] as bool? ?? true),
      _ => null,
    },
  );

  final OpeningPage opening;
  final List<String> roles;
  final List<TeamAlert> alerts;

  /// Résumé du soir ; null si la console l'a coupé ou si le rôle ne lit pas les montants.
  final ({int hour, bool on})? digest;
}

class RulesRepository {
  RulesRepository(this._client);

  final SupabaseClient _client;

  Future<T> _guard<T>(Future<T> Function() op) async {
    try {
      return await op();
    } on PostgrestException catch (e) {
      if (const {'22023', 'P0002', '42501'}.contains(e.code)) throw CatalogFailure(e.message);
      throw mapCatalogError(e);
    } catch (e) {
      throw mapCatalogError(e);
    }
  }

  Future<Map<String, dynamic>> settings() => _guard(() => _client.rpc<Map<String, dynamic>>('admin_get_settings'));

  Future<void> save(Map<String, dynamic> values) =>
      _guard(() async => _client.rpc<dynamic>('admin_update_settings', params: {'p_values': values}));

  /// Guide de démarrage montré une fois de plus à tout le monde ; rend sa nouvelle version.
  Future<int> showGuideAgain() => _guard(() async => (await _client.rpc<num>('admin_show_guide_again')).toInt());

  Future<int> openCarts() => _guard(() async => (await _client.rpc<num>('admin_open_carts')).toInt());

  static CategoryRates _rates(Map<String, dynamic> j) => (
    general: j['general_rate'] as num? ?? 0,
    canEdit: j['can_edit'] as bool? ?? false,
    categories: [
      for (final c in (j['categories'] as List? ?? const []).cast<Map<String, dynamic>>())
        (
          id: c['id'] as String,
          name: c['name'] as String,
          products: (c['products'] as num? ?? 0).toInt(),
          rate: c['rate'] as num?,
        ),
    ],
  );

  Future<CategoryRates> categoryRates() =>
      _guard(() async => _rates(await _client.rpc<Map<String, dynamic>>('admin_category_commissions')));

  /// Taux général, puis taux par catégorie (null : reprend le taux général).
  Future<void> saveRates({num? general, Map<String, num?> categories = const {}}) => _guard(() async {
    if (general != null) {
      await _client.rpc<dynamic>('admin_set_commission', params: {'p_rate': general, 'p_shop_id': null});
    }
    if (categories.isNotEmpty) {
      await _client.rpc<dynamic>('admin_set_category_commissions', params: {'p_rates': categories});
    }
  });

  Future<TeamSettings> mySettings() =>
      _guard(() async => TeamSettings.fromJson(await _client.rpc<Map<String, dynamic>>('my_team_settings')));

  Future<TeamSettings> setMySettings(Map<String, Object> values) => _guard(
    () async => TeamSettings.fromJson(
      await _client.rpc<Map<String, dynamic>>('set_my_team_settings', params: {'p_values': values}),
    ),
  );
}

final rulesRepositoryProvider = Provider<RulesRepository>((ref) => RulesRepository(ref.watch(supabaseClientProvider)));

final rulesSettingsProvider = FutureProvider.autoDispose<Map<String, dynamic>>(
  (ref) => ref.watch(rulesRepositoryProvider).settings(),
  retry: (_, _) => null,
);
final categoryRatesProvider = FutureProvider.autoDispose<CategoryRates>(
  (ref) => ref.watch(rulesRepositoryProvider).categoryRates(),
  retry: (_, _) => null,
);
final teamSettingsProvider = FutureProvider.autoDispose<TeamSettings>((ref) {
  ref.watch(currentUserIdProvider);
  return ref.watch(rulesRepositoryProvider).mySettings();
}, retry: (_, _) => null);
