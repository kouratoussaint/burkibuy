import 'package:supabase_flutter/supabase_flutter.dart';

import '../../catalog/data/catalog_repository.dart';
import '../../loyalty/data/loyalty_repository.dart' show LoyaltyConfig;
import 'order_shop.dart';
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
  'closed': 'Terminée',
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
    this.awaitingPayment = false,
    this.shopName,
    this.shopId,
    this.shopLogo,
    this.phone,
    this.sellerDelivers = false,
    this.late = false,
    this.parts = 1,
    int? dueFcfa,
  }) : dueFcfa = dueFcfa ?? totalFcfa;

  factory AdminOrderRow.fromJson(Map<String, dynamic> j) => AdminOrderRow(
    id: j['id'] as String,
    number: j['number'] as String,
    status: j['status'] as String,
    fulfillment: j['fulfillment'] == 'pickup' ? Fulfillment.pickup : Fulfillment.delivery,
    totalFcfa: (j['total_fcfa'] as num).toInt(),
    dueFcfa: (j['due_fcfa'] as num?)?.toInt(),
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
    awaitingPayment: j['awaiting_payment'] as bool? ?? false,
    shopName: j['shop_name'] as String?,
    shopId: j['shop_id'] as String?,
    shopLogo: j['shop_logo'] as String?,
    phone: j['phone'] as String?,
    sellerDelivers: j['handed_by'] == 'seller',
    late: j['late'] as bool? ?? false,
    parts: (j['parts'] as num?)?.toInt() ?? 1,
  );

  final String id;
  final String number;
  final String status;
  final Fulfillment fulfillment;
  final int totalFcfa;

  /// Dû à la boutique ou à BurkiBuy, sans la livraison payée au livreur (B87).
  final int dueFcfa;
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

  /// Payée à la commande, pas encore payée : la boutique ne l'a pas encore reçue (29/12/2026).
  final bool awaitingPayment;

  /// Vendeur ; vide pour une vente de BurkiBuy.
  final String? shopName;
  final String? shopId;
  final String? shopLogo;

  /// Téléphone du client, pour lui écrire depuis la liste.
  final String? phone;
  final bool sellerDelivers;

  /// Vendeur sans réponse au-delà du délai réglé.
  final bool late;
  final int parts;
}

/// Part d'un vendeur, vue par l'équipe.
class AdminOrderPart {
  const AdminOrderPart({
    required this.id,
    required this.number,
    required this.status,
    required this.fulfillment,
    required this.sellerDelivers,
    required this.shop,
    required this.createdAt,
    required this.itemsFcfa,
    required this.deliveryFcfa,
    required this.items,
    this.discountFcfa = 0,
    this.paidFcfa = 0,
    this.totalFcfa = 0,
    this.late = false,
    this.remindedAt,
    this.steps = const {},
    int? dueFcfa,
  }) : dueFcfa = dueFcfa ?? totalFcfa;

  factory AdminOrderPart.fromJson(Map<String, dynamic> j) => AdminOrderPart(
    id: j['id'] as String,
    number: j['number'] as String,
    status: j['status'] as String,
    fulfillment: j['fulfillment'] == 'pickup' ? Fulfillment.pickup : Fulfillment.delivery,
    sellerDelivers: j['handed_by'] == 'seller',
    shop: OrderShop.parse(j['shop']),
    createdAt: DateTime.parse(j['created_at'] as String).toLocal(),
    itemsFcfa: (j['items_total_fcfa'] as num).toInt(),
    deliveryFcfa: (j['delivery_fee_fcfa'] as num).toInt(),
    discountFcfa: (j['discount_fcfa'] as num? ?? 0).toInt(),
    paidFcfa: (j['paid_fcfa'] as num? ?? 0).toInt(),
    totalFcfa: (j['total_fcfa'] as num).toInt(),
    dueFcfa: (j['due_fcfa'] as num?)?.toInt(),
    late: j['late'] as bool? ?? false,
    remindedAt: j['reminded_at'] == null ? null : DateTime.parse(j['reminded_at'] as String).toLocal(),
    steps: {
      for (final e in (j['steps'] as Map? ?? const {}).entries)
        e.key as String: DateTime.parse(e.value as String).toLocal(),
    },
    items: [
      for (final i in (j['items'] as List? ?? const []).cast<Map<String, dynamic>>())
        (name: i['name'] as String, quantity: (i['quantity'] as num).toInt()),
    ],
  );

  final String id;
  final String number;
  final String status;
  final Fulfillment fulfillment;
  final bool sellerDelivers;
  final OrderShop shop;
  final DateTime createdAt;
  final int itemsFcfa;
  final int deliveryFcfa;
  final int discountFcfa;
  final int paidFcfa;
  final int totalFcfa;

  /// Dû à la boutique ou à BurkiBuy, sans la livraison payée au livreur (B87).
  final int dueFcfa;
  final bool late;
  final DateTime? remindedAt;
  final Map<String, DateTime> steps;
  final List<({String name, int quantity})> items;

  int get articles => items.fold(0, (n, i) => n + i.quantity);
}

/// Commande entière d'un client : toutes ses parts.
class AdminOrderGroup {
  const AdminOrderGroup({
    required this.number,
    required this.customer,
    required this.createdAt,
    required this.totalFcfa,
    required this.parts,
    this.place = '',
    this.canManage = false,
    this.canCancel = false,
  });

  factory AdminOrderGroup.fromJson(Map<String, dynamic> j) => AdminOrderGroup(
    number: j['number'] as String,
    customer: j['customer'] as String? ?? 'Client',
    createdAt: DateTime.parse(j['created_at'] as String).toLocal(),
    totalFcfa: (j['total_fcfa'] as num).toInt(),
    place: [j['district'], j['city']].whereType<String>().join(', '),
    canManage: j['can_manage'] as bool? ?? false,
    canCancel: j['can_cancel'] as bool? ?? false,
    parts: [for (final p in (j['parts'] as List).cast<Map<String, dynamic>>()) AdminOrderPart.fromJson(p)],
  );

  final String number;
  final String customer;
  final DateTime createdAt;
  final int totalFcfa;
  final String place;
  final bool canManage;
  final bool canCancel;
  final List<AdminOrderPart> parts;
}

/// [late] : commandes que leur vendeur n'a pas confirmées à temps.
/// [awaiting] : commandes payées à la commande et pas encore payées (lot C1), comptées parmi les « reçues ».
typedef AdminOrderList = ({List<AdminOrderRow> items, Map<String, int> counts, int late, int awaiting});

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
    this.channel = 'app',
    this.createdByName,
    this.canEdit = false,
    this.editLines = const [],
    this.loyaltyReward,
    this.loyaltyBalance,
    this.loyaltyConfig,
    this.loyaltyUnits = const {},
    this.customerNotes,
    this.canRemindPayment = false,
    this.paymentRemindedAt,
  });

  /// Lot C1 : rappel au client d'une commande payée à la commande et pas encore payée (une fois par heure au plus).
  final bool canRemindPayment;
  final DateTime? paymentRemindedAt;

  factory AdminOrderDetail.fromJson(Map<String, dynamic> j) {
    final c = j['customer'] as Map? ?? const {};
    final reward = j['loyalty_reward'] as Map?;
    return AdminOrderDetail(
      customerNotes: parseCustomerNotes(j['customer_notes'] as Map?),
      loyaltyReward: reward == null
          ? null
          : (
              variantId: reward['variant_id'] as String,
              points: (reward['points'] as num).toInt(),
              tier: (reward['tier'] as num?)?.toInt(),
            ),
      loyaltyBalance: (j['loyalty_balance'] as num?)?.toInt(),
      loyaltyConfig: j['loyalty_config'] is Map
          ? LoyaltyConfig.fromJson((j['loyalty_config'] as Map).cast<String, dynamic>())
          : null,
      loyaltyUnits: {
        for (final e in ((j['loyalty_units'] as Map?) ?? const {}).entries) e.key.toString(): (e.value as num).toInt(),
      },
      proofs: [for (final p in (j['proofs'] as List? ?? const []).cast<Map<String, dynamic>>()) OrderProof.fromJson(p)],
      canReviewProofs: j['can_review_proofs'] as bool? ?? false,
      canRemindPayment: j['can_remind_payment'] as bool? ?? false,
      paymentRemindedAt: DateTime.tryParse(j['payment_reminded_at'] as String? ?? '')?.toLocal(),
      quickMessages: [for (final m in (j['quick_messages'] as List? ?? const [])) m.toString()],
      order: OrderDetail.fromJson(j),
      customerId: c['id'] as String?,
      customerName: c['name'] as String?,
      customerWhatsapp: c['whatsapp'] as String?,
      customerEmail: c['email'] as String?,
      canDecideChanges: j['can_decide_changes'] as bool? ?? false,
      channel: j['channel'] as String? ?? 'app',
      createdByName: j['created_by_name'] as String?,
      canEdit: j['can_edit'] as bool? ?? false,
      editLines: [
        for (final l in (j['edit_lines'] as List? ?? const []).cast<Map<String, dynamic>>())
          NewOrderLine(
            productId: l['product_id'] as String,
            productName: l['product_name'] as String,
            variantId: l['variant_id'] as String,
            color: l['color'] as String?,
            size: l['size'] as String?,
            quantity: (l['quantity'] as num).toInt(),
            totalFcfa: 0,
          ),
      ],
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

  static ({int count, String body, DateTime at, String? author})? parseCustomerNotes(Map<dynamic, dynamic>? cn) {
    final last = cn?['last'] as Map?;
    if (cn == null || last == null || (cn['count'] as num? ?? 0) == 0) return null;
    return (
      count: (cn['count'] as num).toInt(),
      body: last['body'] as String,
      at: DateTime.parse(last['created_at'] as String),
      author: last['author'] as String?,
    );
  }

  final OrderDetail order;

  /// Rappel des notes de l'équipe sur le client (P2-A, C14) : nombre et dernière note.
  final ({int count, String body, DateTime at, String? author})? customerNotes;

  /// Captures de paiement envoyées pour cette commande (payments.record).
  final List<OrderProof> proofs;
  final bool canReviewProofs;

  /// Messages rapides proposés au changement d'étape (réglage orders.quick_messages).
  final List<String> quickMessages;
  final String? customerId;
  final String? customerName;
  final String? customerWhatsapp;
  final String? customerEmail;

  /// Origine : app (le client) ou saisie par l'équipe (whatsapp, phone, shop) — lot C1.
  final String channel;
  final String? createdByName;

  /// Lot C2 : modifiable avant la préparation, avec ses lignes actuelles.
  final bool canEdit;
  final List<NewOrderLine> editLines;

  /// Lot FI-2 : récompense de fidélité appliquée, solde du client, réglages et prix d'une unité par couleur · taille.
  final StaffReward? loyaltyReward;
  final int? loyaltyBalance;
  final LoyaltyConfig? loyaltyConfig;
  final Map<String, int> loyaltyUnits;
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
    this.courierFeeFcfa = 0,
    this.offeredFcfa = 0,
    this.address,
    this.deliveryDate,
    this.courierId,
    this.courierName,
    this.customerName,
    int? dueFcfa,
  }) : dueFcfa = dueFcfa ?? totalFcfa;

  factory DeliveryRow.fromJson(Map<String, dynamic> j) => DeliveryRow(
    id: j['id'] as String,
    number: j['number'] as String,
    status: j['status'] as String,
    contactPhone: j['contact_phone'] as String?,
    totalFcfa: (j['total_fcfa'] as num).toInt(),
    dueFcfa: (j['due_fcfa'] as num?)?.toInt(),
    articles: (j['articles'] as num? ?? 0).toInt(),
    balanceFcfa: (j['balance_fcfa'] as num? ?? j['total_fcfa'] as num).toInt(),
    courierFeeFcfa: j['delivery_apart'] == true ? (j['delivery_fee_fcfa'] as num? ?? 0).toInt() : 0,
    offeredFcfa: (j['delivery_offered_fcfa'] as num? ?? 0).toInt(),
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

  /// Dû à la boutique ou à BurkiBuy, sans la livraison payée au livreur (B87).
  final int dueFcfa;

  /// Reste à payer (lot 8.3), sans la livraison.
  final int balanceFcfa;

  /// Livraison que le client remet au livreur en espèces.
  final int courierFeeFcfa;

  /// Livraison offerte : à payer au livreur par BurkiBuy.
  final int offeredFcfa;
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

  Future<AdminOrderList> list({String? status, String? search, bool late = false, DateTime? from, String? shopId}) =>
      _guard(() async {
        final r = await _client.rpc<Map<String, dynamic>>(
          'admin_list_orders',
          params: {
            'p_status': status,
            'p_search': search,
            'p_limit': 200,
            'p_shop_id': ?shopId,
            if (late) 'p_late': true,
            if (from != null) 'p_from': from.toIso8601String().substring(0, 10),
          },
        );
        return (
          items: [for (final i in (r['items'] as List).cast<Map<String, dynamic>>()) AdminOrderRow.fromJson(i)],
          counts: {for (final e in (r['counts'] as Map).entries) e.key as String: (e.value as num).toInt()},
          late: (r['late'] as num?)?.toInt() ?? 0,
          awaiting: (r['awaiting'] as num?)?.toInt() ?? 0,
        );
      });

  Future<AdminOrderGroup> group(String id) => _guard(
    () async => AdminOrderGroup.fromJson(
      await _client.rpc<Map<String, dynamic>>('admin_order_group', params: {'p_order_id': id}),
    ),
  );

  /// Lot C1 : rappelle au client de payer une commande qui attend son paiement.
  Future<void> remindPayment(String id) =>
      _guard(() async => _client.rpc<dynamic>('admin_remind_order_payment', params: {'p_order_id': id}));

  Future<void> remindSeller(String id) =>
      _guard(() async => _client.rpc<dynamic>('admin_remind_seller', params: {'p_order_id': id}));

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

  // --- Lot C1 : commande saisie par l'équipe ---------------------------------------------------------------

  /// Client retrouvé par son WhatsApp (préremplit le nom), null si inconnu.
  Future<FoundCustomer?> findCustomer(String phone) => _guard(() async {
    final r = await _client.rpc<Map<String, dynamic>?>('admin_find_customer', params: {'p_phone': phone});
    return r == null ? null : FoundCustomer.fromJson(r);
  });

  /// Prix d'une ligne calculé par le serveur (sans devis enregistré) ; refusé si le stock ne suffit pas.
  Future<int> quoteLine(String productId, String variantId, int quantity) => _guard(() async {
    final r = await _client.rpc<Map<String, dynamic>>(
      'compute_quote',
      params: {
        'p_product_id': productId,
        'p_lines': [
          {'variant_id': variantId, 'quantity': quantity},
        ],
      },
    );
    return (r['total_fcfa'] as num).toInt();
  });

  /// Frais de livraison réglés pour une ville (null si aucun).
  Future<int?> deliveryFee(String city) async {
    try {
      return (await _client.rpc<num?>('delivery_quote', params: {'p_city': city}))?.toInt();
    } catch (_) {
      return null;
    }
  }

  /// Lot C2 : modifie une commande avant sa préparation ; null = inchangé. Renvoie le nouveau total.
  Future<int> updateOrder(
    String orderId, {
    List<NewOrderLine>? lines,
    int? deliveryFee,
    int? discount,
    String reason = '',
    Map<String, dynamic>? loyalty,
  }) => _guard(() async {
    final r = await _client.rpc<Map<String, dynamic>>(
      'admin_update_order',
      params: {
        'p_order_id': orderId,
        'p_items': lines == null
            ? null
            : [
                for (final l in lines)
                  {
                    'product_id': l.productId,
                    'lines': [
                      {'variant_id': l.variantId, 'quantity': l.quantity},
                    ],
                  },
              ],
        'p_delivery_fee': deliveryFee,
        'p_discount': discount,
        'p_reason': reason.trim().isEmpty ? null : reason.trim(),
        'p_loyalty': loyalty,
      },
    );
    return (r['total_fcfa'] as num).toInt();
  });

  Future<({String id, String number})> createOrder(NewOrderDraft d) => _guard(() async {
    final r = await _client.rpc<Map<String, dynamic>>('admin_create_order', params: d.toParams());
    return (id: r['id'] as String, number: r['number'] as String);
  });
}

/// Client trouvé par son numéro (lot C1).
class FoundCustomer {
  const FoundCustomer({
    required this.id,
    this.lastName,
    this.firstName,
    this.isGuest = false,
    this.ordersCount = 0,
    this.loyaltyBalance = 0,
    this.email,
  });

  factory FoundCustomer.fromJson(Map<String, dynamic> j) => FoundCustomer(
    email: j['email'] as String?,
    id: j['id'] as String,
    lastName: j['last_name'] as String?,
    firstName: j['first_name'] as String?,
    isGuest: j['is_guest'] as bool? ?? false,
    ordersCount: (j['orders_count'] as num?)?.toInt() ?? 0,
    loyaltyBalance: (j['loyalty_balance'] as num?)?.toInt() ?? 0,
  );

  final String id;
  final String? lastName;
  final String? firstName;
  final bool isGuest;
  final int ordersCount;

  /// Lot FI-2 : solde de points du client.
  final int loyaltyBalance;

  /// D96 : adresse e-mail connue (compte ou facultative).
  final String? email;

  /// Nom puis prénom (règle d'identité du 16/12).
  String get name => [lastName, firstName].whereType<String>().where((s) => s.isNotEmpty).join(' ');
}

/// Ligne d'une commande saisie par l'équipe.
class NewOrderLine {
  const NewOrderLine({
    required this.productId,
    required this.productName,
    required this.variantId,
    required this.quantity,
    required this.totalFcfa,
    this.color,
    this.size,
  });

  final String productId;
  final String productName;
  final String variantId;
  final String? color;
  final String? size;
  final int quantity;
  final int totalFcfa;

  String get detail => [?color, ?size, '× $quantity'].where((s) => s.isNotEmpty).join(' · ');
}

/// Canaux d'une commande saisie par l'équipe.
const orderChannels = {'whatsapp': 'WhatsApp', 'phone': 'Téléphone', 'shop': 'En boutique'};

/// Normalise un numéro saisi : 8 chiffres → +226… ; null si invalide.
String? normalizePhone(String raw) {
  final v = raw.replaceAll(RegExp(r'[\s.-]'), '');
  final full = RegExp(r'^[0-9]{8}$').hasMatch(v) ? '+226$v' : v;
  return RegExp(r'^\+[1-9][0-9]{7,14}$').hasMatch(full) ? full : null;
}

/// Brouillon d'une commande saisie par l'équipe (lot C1).
class NewOrderDraft {
  const NewOrderDraft({
    this.phone = '',
    this.lastName = '',
    this.firstName = '',
    this.email = '',
    this.customerId,
    this.lines = const [],
    this.delivery = false,
    this.city = '',
    this.district = '',
    this.landmark = '',
    this.deliveryFee,
    this.note = '',
    this.channel = 'whatsapp',
    this.confirm = true,
    this.paymentAmount = 0,
    this.paymentMethod = 'cash',
    this.reward,
    this.pointsOff = 0,
  });

  final String phone;
  final String lastName;
  final String firstName;

  /// D96 : e-mail facultatif du client (nouveau client ou client connu sans adresse).
  final String email;
  final String? customerId;
  final List<NewOrderLine> lines;
  final bool delivery;
  final String city;
  final String district;
  final String landmark;
  final int? deliveryFee;
  final String note;
  final String channel;
  final bool confirm;
  final int paymentAmount;
  final String paymentMethod;

  /// Lot FI-2 : points du client utilisés sur un article, et la réduction qu'ils donnent.
  final StaffReward? reward;
  final int pointsOff;

  int get itemsTotal => lines.fold(0, (s, l) => s + l.totalFcfa);
  int get fee => delivery ? (deliveryFee ?? 0) : 0;
  int get total => itemsTotal + fee - pointsOff;

  /// Problème bloquant, ou null si la commande peut être créée.
  String? get problem {
    if (normalizePhone(phone) == null) {
      return 'Numéro WhatsApp du client : 8 chiffres, ou format international (+226…).';
    }
    if (customerId == null && lastName.trim().isEmpty && firstName.trim().isEmpty) {
      return 'Nom du client obligatoire pour un nouveau client.';
    }
    if (lines.isEmpty) return 'Ajoutez au moins un article.';
    if (delivery && city.trim().isEmpty) return 'Ville de livraison obligatoire.';
    // La livraison se paie en espèces au livreur (B87).
    if (paymentAmount > total - fee) {
      return 'Le montant payé dépasse le prix des articles : la livraison se paie en espèces au livreur.';
    }
    return null;
  }

  Map<String, dynamic> toParams() => {
    'p_customer': {
      ...customerId != null
          ? {'user_id': customerId}
          : {'phone': phone, 'last_name': lastName.trim(), 'first_name': firstName.trim()},
      if (email.trim().isNotEmpty) 'email': email.trim(),
    },
    'p_items': [
      for (final l in lines)
        {
          'product_id': l.productId,
          'lines': [
            {'variant_id': l.variantId, 'quantity': l.quantity},
          ],
        },
    ],
    'p_fulfillment': delivery ? 'delivery' : 'pickup',
    'p_address': delivery ? {'city': city.trim(), 'district': district.trim(), 'landmark': landmark.trim()} : null,
    'p_delivery_fee': delivery ? deliveryFee : null,
    'p_note': note.trim().isEmpty ? null : note.trim(),
    'p_channel': channel,
    'p_confirm': confirm,
    'p_payment': paymentAmount > 0 ? {'amount': paymentAmount, 'method': paymentMethod} : null,
    'p_loyalty': reward != null && customerId != null ? staffRewardParam(reward!) : null,
  };

  NewOrderDraft copyWith({
    String? phone,
    String? lastName,
    String? firstName,
    String? email,
    String? Function()? customerId,
    List<NewOrderLine>? lines,
    bool? delivery,
    String? city,
    String? district,
    String? landmark,
    int? Function()? deliveryFee,
    String? note,
    String? channel,
    bool? confirm,
    int? paymentAmount,
    String? paymentMethod,
    StaffReward? Function()? reward,
    int? pointsOff,
  }) => NewOrderDraft(
    phone: phone ?? this.phone,
    lastName: lastName ?? this.lastName,
    firstName: firstName ?? this.firstName,
    email: email ?? this.email,
    customerId: customerId != null ? customerId() : this.customerId,
    lines: lines ?? this.lines,
    delivery: delivery ?? this.delivery,
    city: city ?? this.city,
    district: district ?? this.district,
    landmark: landmark ?? this.landmark,
    deliveryFee: deliveryFee != null ? deliveryFee() : this.deliveryFee,
    note: note ?? this.note,
    channel: channel ?? this.channel,
    confirm: confirm ?? this.confirm,
    paymentAmount: paymentAmount ?? this.paymentAmount,
    paymentMethod: paymentMethod ?? this.paymentMethod,
    reward: reward != null ? reward() : this.reward,
    pointsOff: pointsOff ?? this.pointsOff,
  );
}

/// Récompense choisie par l'équipe (lot FI-2) : un article (couleur · taille), des points ou un palier.
typedef StaffReward = ({String variantId, int points, int? tier});

Map<String, dynamic> staffRewardParam(StaffReward r) => {
  'variant_id': r.variantId,
  'points': r.points,
  'tier': ?r.tier,
};
