import 'package:supabase_flutter/supabase_flutter.dart';

import '../../catalog/data/catalog_repository.dart';
import 'orders_repository.dart';

/// Libellé équipe d'un statut interne (rapport de phase 1 §7.5).
const staffStatusLabels = <String, String>{
  'received': 'Reçue',
  'technical_check': 'Contrôle technique',
  'human_review': 'Revue humaine',
  'correction_requested': 'Correction demandée',
  'approved': 'Confirmée',
  'production_preparation': 'En préparation',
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
  'approved' => 'Confirmer la commande',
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
    this.city,
    this.thumbs = const [],
    this.paidFcfa = 0,
    this.payMethod,
    this.proofPending = false,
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
    city: j['city'] as String?,
    thumbs: [for (final t in (j['thumbs'] as List? ?? const [])) t as String],
    paidFcfa: (j['paid_fcfa'] as num? ?? 0).toInt(),
    payMethod: j['pay_method'] as String?,
    proofPending: j['proof_pending'] as bool? ?? false,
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
  final String? city;
  final List<String> thumbs;
  final int paidFcfa;

  /// orange_money, moov_money, mobile_money, cash, other ou null (rien payé).
  final String? payMethod;
  final bool proofPending;
}

typedef AdminOrderList = ({List<AdminOrderRow> items, Map<String, int> counts});

typedef OrderTransition = ({String toStatus, bool requiresComment, String? blockedReason});

typedef OrderNote = ({String id, String body, DateTime at, String? author});

/// Fiche équipe : le suivi client plus le contact, les notes internes et les actions permises.
/// Capture de paiement d'une commande (fiche commande de l'équipe).
class OrderProof {
  const OrderProof({
    required this.id,
    required this.method,
    required this.amountFcfa,
    required this.status,
    required this.createdAt,
    this.imagePath,
    this.rejectReason,
    this.reviewer,
  });

  factory OrderProof.fromJson(Map<String, dynamic> j) => OrderProof(
    id: j['id'] as String,
    method: j['method'] as String,
    amountFcfa: (j['amount_fcfa'] as num).toInt(),
    status: j['status'] as String,
    createdAt: DateTime.parse(j['created_at'] as String),
    imagePath: j['image_path'] as String?,
    rejectReason: j['reject_reason'] as String?,
    reviewer: j['reviewer'] as String?,
  );

  final String id;
  final String method;
  final int amountFcfa;

  /// pending, validated ou rejected.
  final String status;
  final DateTime createdAt;
  final String? imagePath;
  final String? rejectReason;
  final String? reviewer;
}

class AdminOrderDetail {
  const AdminOrderDetail({
    required this.order,
    required this.transitions,
    required this.notes,
    required this.canDecideChanges,
    this.customerId,
    this.customerName,
    this.customerWhatsapp,
    this.customerEmail,
    this.proofs = const [],
    this.canReviewProofs = false,
    this.quickMessages = const [],
  });

  factory AdminOrderDetail.fromJson(Map<String, dynamic> j) {
    final c = j['customer'] as Map? ?? const {};
    return AdminOrderDetail(
      proofs: [for (final p in (j['proofs'] as List? ?? const []).cast<Map<String, dynamic>>()) OrderProof.fromJson(p)],
      canReviewProofs: j['can_review_proofs'] as bool? ?? false,
      quickMessages: [for (final m in (j['quick_messages'] as List? ?? const [])) m.toString()],
      order: OrderDetail.fromJson(j),
      customerId: c['id'] as String?,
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

  /// Captures de paiement envoyées pour cette commande (payments.record).
  final List<OrderProof> proofs;
  final bool canReviewProofs;

  /// Messages rapides proposés au changement d'étape (réglage orders.quick_messages).
  final List<String> quickMessages;
  final String? customerId;
  final String? customerName;
  final String? customerWhatsapp;
  final String? customerEmail;
  final bool canDecideChanges;
  final List<OrderTransition> transitions;
  final List<OrderNote> notes;
}

/// Module Commandes de l'administration (lot 6.7) : tout passe par des RPC contrôlées par le serveur.
/// Livraison à faire (lot 8.2), lue par courier_deliveries.
class DeliveryRow {
  const DeliveryRow({
    required this.id,
    required this.number,
    required this.status,
    required this.contactPhone,
    required this.totalFcfa,
    required this.articles,
    required this.transitions,
    this.balanceFcfa = 0,
    this.address,
    this.deliveryDate,
    this.courierId,
    this.courierName,
    this.customerName,
  });

  factory DeliveryRow.fromJson(Map<String, dynamic> j) => DeliveryRow(
    id: j['id'] as String,
    number: j['number'] as String,
    status: j['status'] as String,
    contactPhone: j['contact_phone'] as String?,
    totalFcfa: (j['total_fcfa'] as num).toInt(),
    articles: (j['articles'] as num? ?? 0).toInt(),
    balanceFcfa: (j['balance_fcfa'] as num? ?? j['total_fcfa'] as num).toInt(),
    address: j['address'] == null ? null : Map<String, dynamic>.from(j['address'] as Map),
    deliveryDate: j['delivery_date'] == null ? null : DateTime.parse(j['delivery_date'] as String),
    courierId: j['courier_id'] as String?,
    courierName: j['courier_name'] as String?,
    customerName: j['customer_name'] as String?,
    transitions: [
      for (final t in (j['transitions'] as List? ?? const []).cast<Map<String, dynamic>>())
        if (t['to_status'] != 'cancelled')
          (to: t['to_status'] as String, requiresComment: t['requires_comment'] as bool? ?? false),
    ],
  );

  final String id;
  final String number;
  final String status;

  /// Vide si le compte du client a été supprimé (lot 9.2).
  final String? contactPhone;
  final int totalFcfa;

  /// Reste à payer (lot 8.3).
  final int balanceFcfa;
  final int articles;
  final Map<String, dynamic>? address;
  final DateTime? deliveryDate;
  final String? courierId;
  final String? courierName;
  final String? customerName;
  final List<({String to, bool requiresComment})> transitions;
}

typedef Courier = ({String id, String name});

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

  Future<List<DeliveryRow>> deliveries({bool all = false}) => _guard(() async {
    final rows = await _client.rpc<List<dynamic>>('courier_deliveries', params: {'p_all': all});
    return [for (final r in rows.cast<Map<String, dynamic>>()) DeliveryRow.fromJson(r)];
  });

  Future<List<Courier>> couriers() => _guard(() async {
    final rows = await _client.rpc<List<dynamic>>('delivery_couriers');
    return [
      for (final r in rows.cast<Map<String, dynamic>>()) (id: r['id'] as String, name: r['name'] as String? ?? ''),
    ];
  });

  Future<void> setDelivery(String orderId, {String? courierId, DateTime? date}) => _guard(
    () async => _client.rpc<dynamic>(
      'set_order_delivery',
      params: {
        'p_order_id': orderId,
        'p_courier_id': courierId,
        'p_date': date == null
            ? null
            : '${date.year}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}',
      },
    ),
  );

  Future<void> decideChange(String requestId, {required bool accept, String? note}) => _guard(
    () async =>
        _client.rpc<dynamic>('decide_change_request', params: {'p_id': requestId, 'p_accept': accept, 'p_note': note}),
  );

  Future<void> addNote(String orderId, String body) =>
      _guard(() async => _client.rpc<dynamic>('add_order_note', params: {'p_order_id': orderId, 'p_body': body}));
}
