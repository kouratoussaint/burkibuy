import 'package:supabase_flutter/supabase_flutter.dart';

import '../../catalog/data/catalog_repository.dart';

enum Fulfillment {
  delivery('delivery', 'Livraison'),
  pickup('pickup', 'Retrait à l’atelier');

  const Fulfillment(this.code, this.label);

  final String code;
  final String label;
}

/// Libellé client d'un statut interne (rapport de phase 1 §7.5).
String orderStatusLabel(String status) => switch (status) {
  'received' => 'Commande reçue',
  'technical_check' || 'human_review' => 'Vérification de la création',
  'correction_requested' => 'Correction demandée',
  'approved' || 'production_preparation' || 'in_production' || 'quality_control' => 'En confection',
  'ready' => 'Prête',
  'ready_for_pickup' => 'Prête au retrait',
  'out_for_delivery' => 'En livraison',
  'delivered' => 'Livrée',
  'collected' => 'Retirée',
  'delivery_failed' || 'returned' => 'Livraison à reprogrammer',
  'closed' => 'Terminée',
  'cancelled' => 'Annulée',
  _ => status,
};

/// Réglages publics du tunnel (modes proposés, lieu de retrait communiqué par l'atelier).
class CheckoutSettings {
  const CheckoutSettings({required this.deliveryEnabled, required this.pickupEnabled, this.pickupPlace});

  factory CheckoutSettings.fromRows(List<Map<String, dynamic>> rows) {
    final v = {for (final r in rows) r['key'] as String: r['value']};
    final place = v['orders.pickup_place'];
    return CheckoutSettings(
      deliveryEnabled: v['orders.delivery_enabled'] as bool? ?? true,
      pickupEnabled: v['orders.pickup_enabled'] as bool? ?? true,
      pickupPlace: place is String && place.trim().isNotEmpty ? place.trim() : null,
    );
  }

  final bool deliveryEnabled;
  final bool pickupEnabled;
  final String? pickupPlace;

  List<Fulfillment> get modes => [if (deliveryEnabled) Fulfillment.delivery, if (pickupEnabled) Fulfillment.pickup];
}

typedef PlacedOrder = ({String id, String number, int totalFcfa, bool replayed});

class OrderSummary {
  const OrderSummary({
    required this.id,
    required this.number,
    required this.status,
    required this.fulfillment,
    required this.totalFcfa,
    required this.createdAt,
    required this.articles,
    this.isSamplePricing = false,
  });

  factory OrderSummary.fromJson(Map<String, dynamic> j) => OrderSummary(
    id: j['id'] as String,
    number: j['number'] as String,
    status: j['status'] as String,
    fulfillment: j['fulfillment'] == 'pickup' ? Fulfillment.pickup : Fulfillment.delivery,
    totalFcfa: (j['total_fcfa'] as num).toInt(),
    createdAt: DateTime.parse(j['created_at'] as String),
    articles: [
      for (final i in (j['order_items'] as List? ?? const []).cast<Map<String, dynamic>>())
        (i['quantity'] as num).toInt(),
    ].fold(0, (a, b) => a + b),
    isSamplePricing: j['is_sample_pricing'] as bool? ?? false,
  );

  final String id;
  final String number;
  final String status;
  final Fulfillment fulfillment;
  final int totalFcfa;
  final DateTime createdAt;
  final int articles;
  final bool isSamplePricing;
}

/// Tunnel de commande (lot 6.4). Le serveur recalcule tout ; la clé d'idempotence rend le rejeu sûr.
class OrdersRepository {
  OrdersRepository(this._client);

  final SupabaseClient _client;

  Future<T> _guard<T>(Future<T> Function() op) async {
    try {
      return await op();
    } on PostgrestException catch (e) {
      if (const {'22023', 'P0002', '55000'}.contains(e.code)) throw CatalogFailure(e.message);
      throw mapCatalogError(e);
    } catch (e) {
      if (e is CatalogFailure) rethrow;
      throw mapCatalogError(e);
    }
  }

  Future<CheckoutSettings> settings() => _guard(() async {
    final rows = await _client.from('app_settings').select('key, value').inFilter('key', [
      'orders.delivery_enabled',
      'orders.pickup_enabled',
      'orders.pickup_place',
    ]);
    return CheckoutSettings.fromRows(rows);
  });

  Future<int> deliveryFee(String city) =>
      _guard(() async => (await _client.rpc<num>('delivery_quote', params: {'p_city': city})).toInt());

  Future<PlacedOrder> place({
    required String idempotencyKey,
    required Fulfillment fulfillment,
    String? addressId,
    String? note,
    int? expectedTotalFcfa,
  }) => _guard(() async {
    final r = await _client.rpc<Map<String, dynamic>>(
      'place_order',
      params: {
        'p_idempotency_key': idempotencyKey,
        'p_fulfillment': fulfillment.code,
        'p_address_id': fulfillment == Fulfillment.delivery ? addressId : null,
        'p_note': note,
        'p_expected_total_fcfa': expectedTotalFcfa,
      },
    );
    return (
      id: r['id'] as String,
      number: r['number'] as String,
      totalFcfa: (r['total_fcfa'] as num).toInt(),
      replayed: r['replayed'] as bool? ?? false,
    );
  });

  Future<List<OrderSummary>> myOrders() => _guard(() async {
    final uid = _client.auth.currentUser?.id;
    if (uid == null) return const <OrderSummary>[];
    final rows = await _client
        .from('orders')
        .select('id, number, status, fulfillment, total_fcfa, created_at, is_sample_pricing, order_items(quantity)')
        .eq('owner_id', uid)
        .order('created_at', ascending: false)
        .limit(50);
    return [for (final r in rows) OrderSummary.fromJson(r)];
  });
}
