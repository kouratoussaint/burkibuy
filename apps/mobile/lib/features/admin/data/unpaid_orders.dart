import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/supabase/providers.dart';
import '../../catalog/data/catalog_repository.dart';

/// Commandes pas encore encaissées (demande du 17/12/2026) : admin_unpaid_orders (stats.finance ou payments.record).
/// Commandes non annulées dont le payé est inférieur au total ; les commandes déjà remises d'abord.
typedef UnpaidOrder = ({
  String id,
  String number,
  String customer,
  String status,
  int total,
  int paid,
  int balance,
  bool handedOver,
});

typedef UnpaidOrders = ({int count, int total, int handedOverCount, int handedOverTotal, List<UnpaidOrder> items});

UnpaidOrders unpaidOrdersFromJson(Map<String, dynamic> j) {
  int n(Object? v) => (v as num? ?? 0).toInt();
  return (
    count: n(j['count']),
    total: n(j['total_fcfa']),
    handedOverCount: n(j['handed_over_count']),
    handedOverTotal: n(j['handed_over_fcfa']),
    items: [
      for (final r in (j['items'] as List? ?? const []).cast<Map<String, dynamic>>())
        (
          id: r['id'] as String,
          number: r['number'] as String,
          customer: r['customer'] as String? ?? 'Client sans nom',
          status: r['status'] as String,
          total: n(r['total_fcfa']),
          paid: n(r['paid_fcfa']),
          balance: n(r['balance_fcfa']),
          handedOver: r['handed_over'] as bool? ?? false,
        ),
    ],
  );
}

final unpaidOrdersProvider = FutureProvider.autoDispose<UnpaidOrders>((ref) async {
  try {
    final j = await ref
        .watch(supabaseClientProvider)
        .rpc<Map<String, dynamic>>('admin_unpaid_orders', params: {'p_limit': 50});
    return unpaidOrdersFromJson(j);
  } catch (e) {
    throw mapCatalogError(e);
  }
});
