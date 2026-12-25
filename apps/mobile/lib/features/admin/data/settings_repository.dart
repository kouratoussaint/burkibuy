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
    this.leadHours = const {'Bobo-Dioulasso': 24},
    this.defaultLeadHours = 48,
    this.quickMessages = const [],
    this.sizes = const ['S', 'M', 'L', 'XL', 'XXL', 'XXXL', 'XXXXL'],
    this.palette = const [],
    this.loyalMin = 2,
    this.relaunchDays = 60,
    this.announcementsWeekly = 2,
    this.growthThreshold = 10,
    this.cancelThreshold = 10,
    this.marginDropPts = 5,
    this.identity = const ShopIdentity(),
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
      leadHours: {
        for (final e in (v['delivery.lead_hours'] as Map? ?? const {}).entries)
          e.key as String: (e.value as num).toInt(),
      },
      defaultLeadHours: (v['delivery.default_lead_hours'] as num? ?? 48).toInt(),
      quickMessages: (v['orders.quick_messages'] as List?)?.whereType<String>().toList() ?? const [],
      sizes:
          (v['catalog.sizes'] as List?)?.whereType<String>().toList() ??
          const ['S', 'M', 'L', 'XL', 'XXL', 'XXXL', 'XXXXL'],
      palette: (v['catalog.color_palette'] as List?)?.whereType<String>().toList() ?? const [],
      loyalMin: (v['customers.loyal_min_orders'] as num? ?? 2).toInt(),
      relaunchDays: (v['customers.relaunch_days'] as num? ?? 60).toInt(),
      announcementsWeekly: (v['announcements.weekly_max'] as num? ?? 2).toInt(),
      growthThreshold: (v['stats.growth_threshold'] as num? ?? 10).toInt(),
      cancelThreshold: (v['stats.cancel_threshold'] as num? ?? 10).toInt(),
      marginDropPts: (v['stats.margin_drop_pts'] as num? ?? 5).toInt(),
      identity: ShopIdentity.fromJson(v['shop.identity'] as Map? ?? const {}),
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

  /// Boutique en ligne (lot F1) : remise, ventes, partage, quantité ; retours, captures, garanties, fiche (F2).
  final ShopDisplay display;

  /// Lot F2 : délais de livraison, messages rapides, tailles et teintes, seuils, identité de la boutique.
  final Map<String, int> leadHours;
  final int defaultLeadHours;
  final List<String> quickMessages;
  final List<String> sizes;
  final List<String> palette;
  final int loyalMin;
  final int relaunchDays;

  /// Annonces aux clients sur 7 jours, au plus (lot C5).
  final int announcementsWeekly;
  final int growthThreshold;
  final int cancelThreshold;

  /// Marge brute à surveiller si elle baisse de plus de N points (P2-B).
  final int marginDropPts;
  final ShopIdentity identity;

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
    'delivery.lead_hours': leadHours,
    'delivery.default_lead_hours': defaultLeadHours,
    'orders.quick_messages': [
      for (final m in quickMessages)
        if (m.trim().isNotEmpty) m.trim(),
    ],
    'catalog.sizes': [
      for (final z in {for (final z in sizes) z.trim().toUpperCase()})
        if (z.isNotEmpty) z,
    ],
    'catalog.color_palette': [for (final c in palette) c.toUpperCase()],
    'customers.loyal_min_orders': loyalMin,
    'customers.relaunch_days': relaunchDays,
    'announcements.weekly_max': announcementsWeekly,
    'stats.growth_threshold': growthThreshold,
    'stats.cancel_threshold': cancelThreshold,
    'stats.margin_drop_pts': marginDropPts,
    'shop.identity': identity.toJson(),
  };
}

/// Identité de la boutique (reçus) ; un champ vide est absent du reçu.
class ShopIdentity {
  const ShopIdentity({
    this.name = 'BurkiBuy',
    this.address = '',
    this.city = '',
    this.phone = '',
    this.email = '',
    this.rccm = '',
    this.ifu = '',
    this.receiptFooter = '',
    this.showWhatsapp = true,
  });

  factory ShopIdentity.fromJson(Map<dynamic, dynamic> j) => ShopIdentity(
    name: j['name'] as String? ?? 'BurkiBuy',
    address: j['address'] as String? ?? '',
    city: j['city'] as String? ?? '',
    phone: j['phone'] as String? ?? '',
    email: j['email'] as String? ?? '',
    rccm: j['rccm'] as String? ?? '',
    ifu: j['ifu'] as String? ?? '',
    receiptFooter: j['receipt_footer'] as String? ?? '',
    showWhatsapp: j['show_whatsapp'] != false,
  );

  final String name;
  final String address;
  final String city;
  final String phone;
  final String email;
  final String rccm;
  final String ifu;
  final String receiptFooter;
  final bool showWhatsapp;

  Map<String, dynamic> toJson() {
    String? v(String s) => s.trim().isEmpty ? null : s.trim();
    return {
      'name': v(name) ?? 'BurkiBuy',
      'address': v(address),
      'city': v(city),
      'phone': v(phone),
      'email': v(email),
      'rccm': v(rccm),
      'ifu': v(ifu),
      'receipt_footer': v(receiptFooter),
      'show_whatsapp': showWhatsapp,
    };
  }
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
