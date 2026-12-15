import 'package:supabase_flutter/supabase_flutter.dart';

import '../../catalog/data/catalog_repository.dart';
import 'orders_repository.dart';

/// Libellé équipe d'un statut interne (rapport de phase 1 §7.5).
const staffStatusLabels = <String, String>{
  'received': 'Reçue',
  'technical_check': 'Contrôle technique',
  'human_review': 'Revue humaine',
  'correction_requested': 'Correction demandée',
  'approved': 'Validée',
  'production_preparation': 'Préparation de production',
  'in_production': 'En production',
  'quality_control': 'Contrôle qualité',
  'ready': 'Prête',
  'ready_for_pickup': 'Prête au retrait',
  'out_for_delivery': 'En livraison',
  'delivered': 'Livrée',
  'collected': 'Retirée',
  'delivery_failed': 'Livraison échouée',
  'returned': 'Retournée',
  'closed': 'Clôturée',
  'cancelled': 'Annulée',
};

String staffStatusLabel(String s) => staffStatusLabels[s] ?? s;

/// Libellé du bouton qui déclenche une transition.
String transitionActionLabel(String to) => switch (to) {
  'cancelled' => 'Annuler la commande',
  'correction_requested' => 'Demander une correction',
  'approved' => 'Valider la commande',
  _ => 'Passer à « ${staffStatusLabel(to)} »',
};

class AdminOrderRow {
  const AdminOrderRow({
    required this.id,
    required this.number,
    required this.status,
    required this.fulfillment,
    required this.totalFcfa,
    required this.createdAt,
    required this.articles,
    this.customerName,
    this.pendingChange = false,
    this.isSamplePricing = false,
  });

  factory AdminOrderRow.fromJson(Map<String, dynamic> j) => AdminOrderRow(
    id: j['id'] as String,
    number: j['number'] as String,
    status: j['status'] as String,
    fulfillment: j['fulfillment'] == 'pickup' ? Fulfillment.pickup : Fulfillment.delivery,
    totalFcfa: (j['total_fcfa'] as num).toInt(),
    createdAt: DateTime.parse(j['created_at'] as String),
    articles: (j['articles'] as num? ?? 0).toInt(),
    customerName: j['customer_name'] as String?,
    pendingChange: j['pending_change'] as bool? ?? false,
    isSamplePricing: j['is_sample_pricing'] as bool? ?? false,
  );

  final String id;
  final String number;
  final String status;
  final Fulfillment fulfillment;
  final int totalFcfa;
  final DateTime createdAt;
  final int articles;
  final String? customerName;
  final bool pendingChange;
  final bool isSamplePricing;
}

typedef AdminOrderList = ({List<AdminOrderRow> items, Map<String, int> counts});

typedef OrderTransition = ({String toStatus, bool requiresComment, String? blockedReason});

typedef OrderNote = ({String id, String body, DateTime at, String? author});

/// Fiche équipe : le suivi client plus le contact, les notes internes et les actions permises.
class AdminOrderDetail {
  const AdminOrderDetail({
    required this.order,
    required this.transitions,
    required this.notes,
    required this.canDecideChanges,
    this.customerName,
    this.customerWhatsapp,
    this.customerEmail,
  });

  factory AdminOrderDetail.fromJson(Map<String, dynamic> j) {
    final c = j['customer'] as Map? ?? const {};
    return AdminOrderDetail(
      order: OrderDetail.fromJson(j),
      customerName: c['name'] as String?,
      customerWhatsapp: c['whatsapp'] as String?,
      customerEmail: c['email'] as String?,
      canDecideChanges: j['can_decide_changes'] as bool? ?? false,
      transitions: [
        for (final t in (j['transitions'] as List? ?? const []).cast<Map<String, dynamic>>())
          (
            toStatus: t['to_status'] as String,
            requiresComment: t['requires_comment'] as bool? ?? false,
            blockedReason: t['blocked_reason'] as String?,
          ),
      ],
      notes: [
        for (final n in (j['notes'] as List? ?? const []).cast<Map<String, dynamic>>())
          (
            id: n['id'] as String,
            body: n['body'] as String,
            at: DateTime.parse(n['created_at'] as String),
            author: n['author'] as String?,
          ),
      ],
    );
  }

  final OrderDetail order;
  final String? customerName;
  final String? customerWhatsapp;
  final String? customerEmail;
  final bool canDecideChanges;
  final List<OrderTransition> transitions;
  final List<OrderNote> notes;
}

/// Module Commandes de l'administration (lot 6.7) : tout passe par des RPC contrôlées par le serveur.
class AdminOrdersRepository {
  AdminOrdersRepository(this._client);

  final SupabaseClient _client;

  Future<T> _guard<T>(Future<T> Function() op) async {
    try {
      return await op();
    } on PostgrestException catch (e) {
      if (const {'22023', 'P0002', '40001'}.contains(e.code)) throw CatalogFailure(e.message);
      throw mapCatalogError(e);
    } catch (e) {
      if (e is CatalogFailure) rethrow;
      throw mapCatalogError(e);
    }
  }

  Future<AdminOrderList> list({String? status, String? search}) => _guard(() async {
    final r = await _client.rpc<Map<String, dynamic>>(
      'admin_list_orders',
      params: {'p_status': status, 'p_search': search, 'p_limit': 100},
    );
    return (
      items: [for (final i in (r['items'] as List).cast<Map<String, dynamic>>()) AdminOrderRow.fromJson(i)],
      counts: {for (final e in (r['counts'] as Map).entries) e.key as String: (e.value as num).toInt()},
    );
  });

  Future<AdminOrderDetail> detail(String id) => _guard(
    () async => AdminOrderDetail.fromJson(
      await _client.rpc<Map<String, dynamic>>('admin_get_order', params: {'p_order_id': id}),
    ),
  );

  Future<void> transition(String id, {required String from, required String to, String? comment}) => _guard(
    () async => _client.rpc<dynamic>(
      'transition_order',
      params: {'p_order_id': id, 'p_from': from, 'p_to': to, 'p_comment': comment},
    ),
  );

  Future<void> decideChange(String requestId, {required bool accept, String? note}) => _guard(
    () async =>
        _client.rpc<dynamic>('decide_change_request', params: {'p_id': requestId, 'p_accept': accept, 'p_note': note}),
  );

  Future<void> addNote(String orderId, String body) =>
      _guard(() async => _client.rpc<dynamic>('add_order_note', params: {'p_order_id': orderId, 'p_body': body}));
}
