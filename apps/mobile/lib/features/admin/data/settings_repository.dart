import 'package:supabase_flutter/supabase_flutter.dart';

import '../../catalog/data/catalog_repository.dart';
import '../../catalog/domain/shop_display.dart';

/// Paramètres de la boutique (lot 8.1), contrôlés et enregistrés par le serveur (settings.manage).
enum CancelRule {
  none('Jamais (le client contacte la boutique)', []),
  received('Tant que la commande est « Reçue »', ['received']),
  approved('Jusqu’à « Confirmée » (avant la préparation)', ['received', 'approved']);

  const CancelRule(this.label, this.statuses);
  final String label;
  final List<String> statuses;
}

class ShopSettings {
  const ShopSettings({
    required this.deliveryEnabled,
    required this.pickupEnabled,
    required this.pickupPlace,
    required this.whatsapp,
    required this.defaultFee,
    required this.cityFees,
    required this.cancel,
    required this.prefix,
    required this.digits,
    required this.cities,
    this.display = const ShopDisplay(),
  });

  factory ShopSettings.fromJson(Map<String, dynamic> v) {
    final statuses = (v['orders.client_cancel_statuses'] as List?)?.cast<String>() ?? const ['received'];
    return ShopSettings(
      deliveryEnabled: v['orders.delivery_enabled'] != false,
      pickupEnabled: v['orders.pickup_enabled'] != false,
      pickupPlace: v['orders.pickup_place'] as String? ?? '',
      whatsapp: v['support.whatsapp_e164'] as String? ?? '',
      defaultFee: (v['delivery.default_fee'] as num?)?.toInt(),
      cityFees: {
        for (final e in (v['delivery.city_fees'] as Map? ?? const {}).entries)
          e.key as String: (e.value as num).toInt(),
      },
      cancel: statuses.contains('approved')
          ? CancelRule.approved
          : (statuses.contains('received') ? CancelRule.received : CancelRule.none),
      prefix: v['orders.number_prefix'] as String? ?? 'MM-',
      digits: (v['orders.number_digits'] as num? ?? 6).toInt(),
      cities: (v['address.cities'] as List?)?.cast<String>() ?? const [],
      display: ShopDisplay.fromSettings(v),
    );
  }

  final bool deliveryEnabled;
  final bool pickupEnabled;
  final String pickupPlace;
  final String whatsapp;
  final int? defaultFee;
  final Map<String, int> cityFees;
  final CancelRule cancel;
  final String prefix;
  final int digits;
  final List<String> cities;

  /// Boutique en ligne (lot F1) : remise, ventes, partage, quantité.
  final ShopDisplay display;

  String get exampleNumber => '$prefix${'1'.padLeft(digits < 1 ? 1 : digits, '0')}';

  Map<String, dynamic> toValues() => {
    'orders.delivery_enabled': deliveryEnabled,
    'orders.pickup_enabled': pickupEnabled,
    'orders.pickup_place': pickupPlace.trim().isEmpty ? null : pickupPlace.trim(),
    'support.whatsapp_e164': whatsapp.replaceAll(' ', '').isEmpty ? null : whatsapp.replaceAll(' ', ''),
    'delivery.default_fee': defaultFee,
    'delivery.city_fees': cityFees,
    'orders.client_cancel_statuses': cancel.statuses,
    'orders.number_prefix': prefix.trim().toUpperCase(),
    'orders.number_digits': digits,
    ...display.toValues(),
  };
}

class SettingsRepository {
  SettingsRepository(this._client);

  final SupabaseClient _client;

  Future<ShopSettings> get() async {
    try {
      return ShopSettings.fromJson(await _client.rpc<Map<String, dynamic>>('admin_get_settings'));
    } catch (e) {
      throw mapCatalogError(e);
    }
  }

  Future<void> save(ShopSettings s) async {
    try {
      await _client.rpc<dynamic>('admin_update_settings', params: {'p_values': s.toValues()});
    } on PostgrestException catch (e) {
      if (e.code == '22023') throw CatalogFailure(e.message);
      throw mapCatalogError(e);
    } catch (e) {
      throw mapCatalogError(e);
    }
  }
}
