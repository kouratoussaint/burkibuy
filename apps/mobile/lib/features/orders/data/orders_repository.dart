import 'package:supabase_flutter/supabase_flutter.dart';

import '../../catalog/data/catalog_repository.dart';
import 'order_shop.dart';

enum Fulfillment {
  delivery('delivery', 'Livraison'),
  pickup('pickup', 'Retrait à la boutique');

  const Fulfillment(this.code, this.label);

  final String code;
  final String label;
}

/// Libellé client d'un statut interne (rapport de phase 1 §7.5).
String orderStatusLabel(String status) => switch (status) {
  'received' => 'Commande reçue',
  'technical_check' || 'human_review' => 'Vérification de la création',
  'correction_requested' => 'Correction demandée',
  'approved' => 'Confirmée',
  'production_preparation' || 'in_production' || 'quality_control' => 'En préparation',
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

/// Étapes de la frise client (parcours de la boutique, lot 7.4), selon le mode de remise.
List<String> orderSteps(Fulfillment f) => [
  'Reçue',
  'Confirmée',
  'En préparation',
  if (f == Fulfillment.delivery) 'En livraison' else 'Prête au retrait',
  if (f == Fulfillment.delivery) 'Livrée' else 'Retirée',
];

/// Étape atteinte (index dans [orderSteps]) ; null pour une commande annulée. La vérification d'une
/// création personnalisée reste à l'étape « Reçue ».
int? orderStepIndex(String status) => switch (status) {
  'received' || 'technical_check' || 'human_review' || 'correction_requested' => 0,
  'approved' => 1,
  'production_preparation' || 'in_production' || 'quality_control' => 2,
  'ready' || 'ready_for_pickup' || 'out_for_delivery' || 'delivery_failed' || 'returned' => 3,
  'delivered' || 'collected' || 'closed' => 4,
  _ => null,
};

String changeRequestStatusLabel(String status) => switch (status) {
  'pending' => 'En attente de réponse de la boutique',
  'accepted' => 'Acceptée',
  'rejected' => 'Refusée',
  'withdrawn' => 'Retirée',
  _ => status,
};

class OrderItemDetail {
  const OrderItemDetail({
    required this.id,
    required this.title,
    required this.productName,
    required this.quantity,
    required this.totalFcfa,
    required this.lines,
    this.techniques = const {},
    this.versionNo,
    this.newerVersionNo,
    this.isCreation = false,
    this.isTemplate = false,
    this.productId,
    this.canReview = false,
    this.review,
  });

  factory OrderItemDetail.fromJson(Map<String, dynamic> j) => OrderItemDetail(
    id: j['id'] as String,
    title: j['title'] as String,
    productName: j['product_name'] as String? ?? '',
    quantity: (j['quantity'] as num).toInt(),
    totalFcfa: (j['total_fcfa'] as num).toInt(),
    techniques: Map<String, String>.from(j['techniques'] as Map? ?? const {}),
    isCreation: j['creation_version_id'] != null,
    isTemplate: j['template_version_id'] != null,
    productId: j['product_id'] as String?,
    canReview: j['can_review'] as bool? ?? false,
    review: j['review'] == null ? null : MyReview.fromJson(Map<String, dynamic>.from(j['review'] as Map)),
    versionNo: (j['version_no'] as num?)?.toInt(),
    newerVersionNo: (j['newer_version_no'] as num?)?.toInt(),
    lines: [
      for (final l in (j['lines'] as List? ?? const []).cast<Map<String, dynamic>>())
        '${[l['size'], l['color_name']].whereType<String>().where((x) => x.isNotEmpty).join(' · ')} × ${l['quantity']}',
    ],
  );

  final String id;
  final String title;
  final String productName;
  final int quantity;
  final int totalFcfa;
  final List<String> lines;
  final Map<String, String> techniques;
  final bool isCreation;

  /// Modèle commandé tel quel (D12) ; ni création ni modèle : article de la boutique (D20).
  final bool isTemplate;
  final int? versionNo;

  final String? productId;

  /// Article reçu : le client peut donner (ou modifier) son avis (lot 7.3).
  final bool canReview;
  final MyReview? review;

  /// Origine affichée après le nom de l'article (vide pour un article de la boutique).
  String get originLabel =>
      isCreation ? ' · ma création${versionNo == null ? '' : ', version $versionNo'}' : (isTemplate ? ' · modèle' : '');

  /// Dernière version enregistrée de la création, si elle est plus récente que celle commandée.
  final int? newerVersionNo;
}

/// Moyen de paiement à la réception (lot 8.3).
enum PaymentMethod {
  cash('cash', 'Espèces'),
  orangeMoney('orange_money', 'Orange Money'),
  moovMoney('moov_money', 'Moov Money'),
  other('other', 'Autre'),

  /// Encaissements saisis avant le détail Orange Money / Moov Money (décision P1 du 15/12/2026) : lisibles, plus
  /// proposés à la saisie.
  mobileMoney('mobile_money', 'Mobile money');

  const PaymentMethod(this.code, this.label);
  final String code;
  final String label;

  /// Moyens proposés à la saisie d'un encaissement.
  static const selectable = [cash, orangeMoney, moovMoney, other];

  static PaymentMethod of(String code) => values.firstWhere((m) => m.code == code, orElse: () => other);
}

/// Encaissement d'une commande, avec son numéro de reçu.
class PaymentView {
  const PaymentView({
    required this.id,
    required this.receiptNumber,
    required this.amountFcfa,
    required this.method,
    required this.receivedAt,
    this.reference,
    this.voided = false,
    this.voidReason,
    this.receivedBy,
  });

  factory PaymentView.fromJson(Map<String, dynamic> j) => PaymentView(
    id: j['id'] as String,
    receiptNumber: j['receipt_number'] as String,
    amountFcfa: (j['amount_fcfa'] as num).toInt(),
    method: PaymentMethod.of(j['method'] as String),
    receivedAt: DateTime.parse(j['received_at'] as String),
    reference: j['reference'] as String?,
    voided: j['voided'] as bool? ?? false,
    voidReason: j['void_reason'] as String?,
    receivedBy: j['received_by'] as String?,
  );

  final String id;
  final String receiptNumber;
  final int amountFcfa;
  final PaymentMethod method;
  final DateTime receivedAt;
  final String? reference;
  final bool voided;
  final String? voidReason;
  final String? receivedBy;
}

/// Avis du client sur une ligne de sa commande.
class MyReview {
  const MyReview({required this.id, required this.rating, this.comment, this.hiddenReason, this.anonymous = false});

  factory MyReview.fromJson(Map<String, dynamic> j) => MyReview(
    id: j['id'] as String,
    rating: (j['rating'] as num).toInt(),
    comment: j['comment'] as String?,
    hiddenReason: j['hidden_reason'] as String?,
    anonymous: j['anonymous'] as bool? ?? false,
  );

  final bool anonymous;
  final String id;
  final int rating;
  final String? comment;

  /// Motif si l'atelier a masqué l'avis.
  final String? hiddenReason;
}

typedef OrderEvent = ({String toStatus, String? comment, DateTime at});

/// Message de l'équipe au client, donné au changement d'étape (maquettes v5).
typedef StepMessage = ({String toStatus, String message, DateTime at, String? author});

class ChangeRequestView {
  const ChangeRequestView({
    required this.id,
    required this.message,
    required this.status,
    required this.createdAt,
    this.priceDeltaFcfa,
    this.proposedVersionNo,
    this.decisionNote,
  });

  factory ChangeRequestView.fromJson(Map<String, dynamic> j) => ChangeRequestView(
    id: j['id'] as String,
    message: j['message'] as String,
    status: j['status'] as String,
    createdAt: DateTime.parse(j['created_at'] as String),
    priceDeltaFcfa: (j['price_delta_fcfa'] as num?)?.toInt(),
    proposedVersionNo: (j['proposed_version_no'] as num?)?.toInt(),
    decisionNote: j['decision_note'] as String?,
  );

  final String id;
  final String message;
  final String status;
  final DateTime createdAt;
  final int? priceDeltaFcfa;
  final int? proposedVersionNo;
  final String? decisionNote;
}

/// Suivi complet d'une commande (RPC get_order) ; les actions permises viennent du serveur.
class OrderDetail {
  const OrderDetail({
    required this.id,
    required this.number,
    required this.status,
    required this.fulfillment,
    required this.contactPhone,
    required this.itemsTotalFcfa,
    required this.deliveryFeeFcfa,
    required this.totalFcfa,
    required this.createdAt,
    required this.items,
    required this.events,
    required this.changeRequests,
    this.address,
    this.note,
    this.pickupPlace,
    this.deliveryDate,
    int? dueFcfa,
    this.deliveryApart = true,
    this.offeredFcfa = 0,
    this.offeredByShop = false,
    this.paidFcfa = 0,
    this.balanceFcfa,
    this.payments = const [],
    this.isSamplePricing = false,
    this.canCancel = false,
    this.canRequestChange = false,
    this.courier,
    this.estimatedDeliveryAt,
    this.leadHours,
    this.thumbs = const {},
    this.stepMessages = const [],
    this.discountFcfa = 0,
    this.promoCode,
    this.loyaltyPointsUsed = 0,
    this.loyaltyDiscountFcfa = 0,
    this.loyaltyEarned,
    this.loyaltyPending,
    this.shop = OrderShop.burkibuy,
    this.sellerDelivers = false,
    this.groupNumber,
    this.part = 1,
    this.parts = 1,
    this.late = false,
    this.remindedAt,
    this.awaitingPayment = false,
    this.partProofFcfa,
    this.canConfirmReceipt = false,
    this.cashToConfirmFcfa = 0,
    this.receivedConfirmedAt,
  }) : dueFcfa = dueFcfa ?? totalFcfa;

  factory OrderDetail.fromJson(Map<String, dynamic> j) {
    final courier = j['courier'];
    final eta = j['estimated_delivery_at'];
    final place = j['pickup_place'];
    return OrderDetail(
      shop: OrderShop.parse(j['shop']),
      sellerDelivers: j['handed_by'] == 'seller',
      groupNumber: j['group_number'] as String?,
      part: (j['part'] as num?)?.toInt() ?? 1,
      parts: (j['parts'] as num?)?.toInt() ?? 1,
      late: j['late'] as bool? ?? false,
      remindedAt: j['reminded_at'] == null ? null : DateTime.parse(j['reminded_at'] as String).toLocal(),
      awaitingPayment: j['awaiting_payment'] as bool? ?? false,
      partProofFcfa: (j['part_proof_fcfa'] as num?)?.toInt(),
      canConfirmReceipt: j['can_confirm_receipt'] as bool? ?? false,
      cashToConfirmFcfa: (j['cash_to_confirm_fcfa'] as num?)?.toInt() ?? 0,
      receivedConfirmedAt: j['received_confirmed_at'] == null
          ? null
          : DateTime.parse(j['received_confirmed_at'] as String).toLocal(),
      id: j['id'] as String,
      number: j['number'] as String,
      status: j['status'] as String,
      fulfillment: j['fulfillment'] == 'pickup' ? Fulfillment.pickup : Fulfillment.delivery,
      address: j['address'] == null ? null : Map<String, dynamic>.from(j['address'] as Map),
      contactPhone: j['contact_phone'] as String?,
      note: j['note'] as String?,
      itemsTotalFcfa: (j['items_total_fcfa'] as num).toInt(),
      deliveryFeeFcfa: (j['delivery_fee_fcfa'] as num).toInt(),
      totalFcfa: (j['total_fcfa'] as num).toInt(),
      dueFcfa: (j['due_fcfa'] as num?)?.toInt(),
      deliveryApart: j['delivery_apart'] as bool? ?? true,
      offeredFcfa: (j['delivery_offered_fcfa'] as num? ?? 0).toInt(),
      offeredByShop: j['delivery_offered_by'] == 'shop',
      discountFcfa: (j['discount_fcfa'] as num?)?.toInt() ?? 0,
      promoCode: j['promo_code'] as String?,
      loyaltyPointsUsed: (j['loyalty_points_used'] as num?)?.toInt() ?? 0,
      loyaltyDiscountFcfa: (j['loyalty_discount_fcfa'] as num?)?.toInt() ?? 0,
      loyaltyEarned: (j['loyalty_earned'] as num?)?.toInt(),
      loyaltyPending: (j['loyalty_pending'] as num?)?.toInt(),
      isSamplePricing: j['is_sample_pricing'] as bool? ?? false,
      createdAt: DateTime.parse(j['created_at'] as String),
      pickupPlace: place is String && place.trim().isNotEmpty ? place : null,
      deliveryDate: j['delivery_date'] == null ? null : DateTime.parse(j['delivery_date'] as String),
      paidFcfa: (j['paid_fcfa'] as num? ?? 0).toInt(),
      balanceFcfa: (j['balance_fcfa'] as num?)?.toInt(),
      payments: [
        for (final p in (j['payments'] as List? ?? const []).cast<Map<String, dynamic>>()) PaymentView.fromJson(p),
      ],
      canCancel: j['can_cancel'] as bool? ?? false,
      canRequestChange: j['can_request_change'] as bool? ?? false,
      courier: courier is Map
          ? (firstName: courier['first_name'] as String? ?? 'Votre livreur', phone: courier['phone'] as String?)
          : null,
      estimatedDeliveryAt: eta is String ? DateTime.parse(eta).toLocal() : null,
      leadHours: (j['lead_hours'] as num?)?.toInt(),
      stepMessages: [
        for (final m in (j['step_messages'] as List? ?? const []).cast<Map<String, dynamic>>())
          (
            toStatus: m['to_status'] as String,
            message: m['message'] as String,
            at: DateTime.parse(m['at'] as String),
            author: m['author'] as String?,
          ),
      ],
      thumbs: {
        for (final e in ((j['thumbs'] as Map?) ?? const {}).entries)
          if (e.value is String) e.key as String: e.value as String,
      },
      items: [
        for (final i in (j['items'] as List? ?? const []).cast<Map<String, dynamic>>()) OrderItemDetail.fromJson(i),
      ],
      events: [
        for (final e in (j['events'] as List? ?? const []).cast<Map<String, dynamic>>())
          (
            toStatus: e['to_status'] as String,
            comment: e['comment'] as String?,
            at: DateTime.parse(e['created_at'] as String),
          ),
      ],
      changeRequests: [
        for (final r in (j['change_requests'] as List? ?? const []).cast<Map<String, dynamic>>())
          ChangeRequestView.fromJson(r),
      ],
    );
  }

  final String id;
  final String number;

  /// Vendeur de cette partie ; il livre lui-même si [sellerDelivers].
  final OrderShop shop;
  final bool sellerDelivers;

  /// Numéro commun à toutes les parties ; [part] sur [parts].
  final String? groupNumber;
  final int part;
  final int parts;

  /// Vendeur sans réponse depuis trop longtemps, et dernier rappel envoyé.
  final bool late;
  final DateTime? remindedAt;

  /// Payée à la commande et pas encore payée : la boutique ne l'a pas encore reçue.
  final bool awaitingPayment;

  /// Capture en vérification pour cette partie (montant de la partie seulement).
  final int? partProofFcfa;

  /// « J'ai bien reçu » proposé (partie remise, pas encore confirmée).
  final bool canConfirmReceipt;

  /// Espèces remises au vendeur, à confirmer par le client.
  final int cashToConfirmFcfa;
  final DateTime? receivedConfirmedAt;
  final String status;
  final Fulfillment fulfillment;

  /// Livreur, visible seulement « En livraison » (Q1, lot 10.2).
  final ({String firstName, String? phone})? courier;

  /// Arrivée estimée (date fixée par la boutique, sinon délai de la ville), livraison en cours seulement.
  final DateTime? estimatedDeliveryAt;

  /// Délai de livraison de la ville, en heures.
  final int? leadHours;

  /// Vignette (chemin du catalogue) de chaque ligne, par identifiant de ligne.
  final Map<String, String> thumbs;

  /// Date de livraison prévue par la boutique (lot 8.2).
  final DateTime? deliveryDate;

  /// Encaissements (lot 8.3) : payé, reste à payer, reçus.
  final int paidFcfa;
  final int? balanceFcfa;
  final List<PaymentView> payments;
  final Map<String, dynamic>? address;

  /// Contact de la commande ; vide si le compte du client a été supprimé (lot 9.2).
  final String? contactPhone;
  final String? note;
  final int itemsTotalFcfa;
  final int deliveryFeeFcfa;

  /// À payer à la boutique ou à BurkiBuy : le total sans la livraison, payée en espèces au livreur (B87).
  final int dueFcfa;

  /// Faux : ancienne commande, déjà payée livraison comprise.
  final bool deliveryApart;

  /// Ce que le client remet au livreur à la réception.
  /// Livraison offerte (lot 5) : frais du livreur, payés par BurkiBuy ou par la boutique ; 0 sinon.
  final int offeredFcfa;
  final bool offeredByShop;

  /// « Livraison offerte par BurkiBuy », « Livraison, au livreur » ou « Livraison ».
  String get deliveryLabel => offeredFcfa > 0
      ? 'Livraison offerte par ${offeredByShop ? 'la boutique' : 'BurkiBuy'}'
      : courierFeeFcfa > 0
      ? 'Livraison, au livreur'
      : 'Livraison';

  int get courierFeeFcfa => deliveryApart && fulfillment == Fulfillment.delivery ? deliveryFeeFcfa : 0;

  /// Remise sur la commande (lots C2 et C3) et code promo utilisé.
  final int discountFcfa;
  final String? promoCode;

  /// Lot FI : points utilisés (leur réduction fait partie de [discountFcfa]), gagnés ou en attente.
  final int loyaltyPointsUsed;
  final int loyaltyDiscountFcfa;
  final int? loyaltyEarned;
  final int? loyaltyPending;
  final int totalFcfa;
  final bool isSamplePricing;
  final DateTime createdAt;
  final String? pickupPlace;
  final bool canCancel;
  final bool canRequestChange;
  final List<OrderItemDetail> items;

  /// Messages de l'équipe par étape, du plus ancien au plus récent.
  final List<StepMessage> stepMessages;

  /// Dernier message de l'équipe pour l'étape en cours.
  StepMessage? get currentMessage => stepMessages.where((m) => m.toStatus == status).lastOrNull;

  final List<OrderEvent> events;
  final List<ChangeRequestView> changeRequests;
}

/// [parts] : nombre de vendeurs, donc de parties à suivre.
/// Partie à payer tout de suite après la commande (boutique sans paiement à la livraison, ou choix du client).
typedef PayNowPart = ({String id, String number, int totalFcfa, String shop});

typedef PlacedOrder = ({
  String id,
  String number,
  int totalFcfa,

  /// Livraisons à payer en espèces aux livreurs.
  int deliveryFcfa,
  bool replayed,
  int parts,
  List<PayNowPart> payNow,
});

/// Une commande du client et ses parties, une par vendeur.
class OrderGroup {
  const OrderGroup({
    required this.number,
    required this.totalFcfa,
    required this.balanceFcfa,
    required this.parts,
    this.deliveryFcfa = 0,
    this.paidFcfa = 0,
    this.proofPending = false,
  });

  factory OrderGroup.fromJson(Map<String, dynamic> j) => OrderGroup(
    number: j['number'] as String,
    totalFcfa: (j['total_fcfa'] as num).toInt(),
    balanceFcfa: (j['balance_fcfa'] as num).toInt(),
    deliveryFcfa: (j['delivery_fcfa'] as num?)?.toInt() ?? 0,
    paidFcfa: (j['paid_fcfa'] as num?)?.toInt() ?? 0,
    proofPending: j['proof_pending'] as bool? ?? false,
    parts: [for (final p in (j['parts'] as List).cast<Map<String, dynamic>>()) OrderDetail.fromJson(p)],
  );

  final String number;

  /// Total et reste à payer, sans les parties annulées.
  final int totalFcfa;
  final int balanceFcfa;

  /// Livraisons à payer en espèces aux livreurs, hors du reste à payer.
  final int deliveryFcfa;
  final int paidFcfa;

  /// Une capture de paiement attend sa vérification.
  final bool proofPending;
  final List<OrderDetail> parts;
}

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
    this.thumbs = const [],
    this.paidFcfa = 0,
    this.proofPending = false,
    this.reviewed = false,
    this.city,
    this.lastMessage,
    this.shopName,
    this.part = 1,
    this.parts = 1,
    int? dueFcfa,
  }) : dueFcfa = dueFcfa ?? totalFcfa;

  factory OrderSummary.fromJson(Map<String, dynamic> j) => OrderSummary(
    thumbs: [for (final t in (j['thumbs'] as List? ?? const [])) t as String],
    paidFcfa: (j['paid_fcfa'] as num? ?? 0).toInt(),
    proofPending: j['proof_pending'] as bool? ?? false,
    reviewed: j['reviewed'] as bool? ?? false,
    city: j['city'] as String?,
    lastMessage: j['last_message'] as String?,
    shopName: j['shop_name'] as String?,
    part: (j['part'] as num?)?.toInt() ?? 1,
    parts: (j['parts'] as num?)?.toInt() ?? 1,
    id: j['id'] as String,
    number: j['number'] as String,
    status: j['status'] as String,
    fulfillment: j['fulfillment'] == 'pickup' ? Fulfillment.pickup : Fulfillment.delivery,
    totalFcfa: (j['total_fcfa'] as num).toInt(),
    dueFcfa: (j['due_fcfa'] as num?)?.toInt(),
    createdAt: DateTime.parse(j['created_at'] as String),
    articles: switch (j['articles']) {
      final num n => n.toInt(),
      _ => [
        for (final i in (j['order_items'] as List? ?? const []).cast<Map<String, dynamic>>())
          (i['quantity'] as num).toInt(),
      ].fold(0, (a, b) => a + b),
    },
    isSamplePricing: j['is_sample_pricing'] as bool? ?? false,
  );

  final String id;
  final String number;
  final String status;
  final Fulfillment fulfillment;
  final int totalFcfa;

  /// Sans la livraison, payée au livreur.
  final int dueFcfa;
  final DateTime createdAt;
  final int articles;
  final bool isSamplePricing;
  final List<String> thumbs;
  final int paidFcfa;
  final bool proofPending;

  /// Tous les articles ont déjà un avis.
  final bool reviewed;
  final String? city;

  /// Message de l'équipe pour l'étape en cours.
  final String? lastMessage;

  /// Vendeur ; vide pour une vente de BurkiBuy. [part] sur [parts] quand la commande vient de plusieurs vendeurs.
  final String? shopName;
  final int part;
  final int parts;

  int get balanceFcfa => status == 'cancelled' ? 0 : (dueFcfa - paidFcfa).clamp(0, dueFcfa);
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

  /// Lot C3 : remise prévue d'un code promo pour le panier actuel ; refus expliqué (CatalogFailure) sinon.
  /// [shopId] : code d'une boutique, il ne baisse que sa partie.
  Future<({String code, int discountFcfa, String? shopId, String? shop})> checkPromoCode(String code) =>
      _guard(() async {
        final r = await _client.rpc<Map<String, dynamic>>('check_promo_code', params: {'p_code': code.trim()});
        if (r['error'] case final String message) throw CatalogFailure(message);
        return (
          code: r['code'] as String,
          discountFcfa: (r['discount_fcfa'] as num).toInt(),
          shopId: r['shop_id'] as String?,
          shop: r['shop'] as String?,
        );
      });

  Future<int> deliveryFee(String city) =>
      _guard(() async => (await _client.rpc<num>('delivery_quote', params: {'p_city': city})).toInt());

  Future<PlacedOrder> place({
    required String idempotencyKey,
    required Fulfillment fulfillment,
    String? addressId,
    String? note,
    int? expectedTotalFcfa,
    String? promoCode,
    Map<String, dynamic>? loyalty,
    Map<String, Fulfillment>? modes,
    Set<String> payNow = const {},
  }) => _guard(() async {
    final r = await _client.rpc<Map<String, dynamic>>(
      'place_order',
      params: {
        'p_idempotency_key': idempotencyKey,
        'p_fulfillment': fulfillment.code,
        'p_address_id': addressId,
        'p_note': note,
        'p_expected_total_fcfa': expectedTotalFcfa,
        'p_promo_code': ?promoCode,
        'p_loyalty': ?loyalty,
        // Remise choisie vendeur par vendeur, quand elle n'est pas la même pour tous.
        if (modes != null) 'p_modes': {for (final e in modes.entries) e.key: e.value.code},
        // Boutiques payées à la commande par choix du client (les autres sont imposées par le serveur).
        if (payNow.isNotEmpty) 'p_pay_now': payNow.toList(),
      },
    );
    return (
      id: r['id'] as String,
      number: r['number'] as String,
      totalFcfa: (r['total_fcfa'] as num).toInt(),
      deliveryFcfa: (r['delivery_fcfa'] as num?)?.toInt() ?? 0,
      replayed: r['replayed'] as bool? ?? false,
      parts: (r['parts'] as num?)?.toInt() ?? 1,
      payNow: [
        for (final o in (r['orders'] as List? ?? const []).cast<Map<String, dynamic>>())
          if (o['pay_first'] == true)
            (
              id: o['id'] as String,
              number: o['number'] as String,
              totalFcfa: (o['total_fcfa'] as num).toInt(),
              shop: o['shop'] as String? ?? '',
            ),
      ],
    );
  });

  Future<List<OrderSummary>> myOrders() => _guard(() async {
    if (_client.auth.currentUser == null) return const <OrderSummary>[];
    final rows = await _client.rpc<List<dynamic>>('my_orders', params: {'p_limit': 50});
    return [for (final r in rows.cast<Map<String, dynamic>>()) OrderSummary.fromJson(r)];
  });

  Future<OrderDetail> detail(String id) => _guard(
    () async => OrderDetail.fromJson(await _client.rpc<Map<String, dynamic>>('get_order', params: {'p_order_id': id})),
  );

  /// Toutes les parties de la commande à laquelle appartient [id].
  Future<OrderGroup> group(String id) => _guard(
    () async =>
        OrderGroup.fromJson(await _client.rpc<Map<String, dynamic>>('my_order_group', params: {'p_order_id': id})),
  );

  /// « J'ai bien reçu » : la partie remise, et les espèces payées au vendeur s'il y en a.
  Future<void> confirmReceived(String id) =>
      _guard(() async => _client.rpc<dynamic>('confirm_order_received', params: {'p_order_id': id}));

  Future<void> cancel(String id, {String? reason}) =>
      _guard(() async => _client.rpc<dynamic>('cancel_order', params: {'p_order_id': id, 'p_reason': reason}));

  Future<void> requestChange(
    String orderId, {
    required String message,
    String? orderItemId,
    bool proposeLatestVersion = false,
  }) => _guard(
    () async => _client.rpc<dynamic>(
      'request_order_change',
      params: {
        'p_order_id': orderId,
        'p_message': message,
        'p_order_item_id': orderItemId,
        'p_propose_latest_version': proposeLatestVersion,
      },
    ),
  );

  Future<void> withdrawChangeRequest(String id) =>
      _guard(() async => _client.rpc<dynamic>('withdraw_change_request', params: {'p_id': id}));

  /// « Racheter » : remet au panier les articles encore disponibles ; (ajoutés, indisponibles).
  Future<({int added, int skipped})> reorder(String orderId) => _guard(() async {
    final r = await _client.rpc<Map<String, dynamic>>('reorder', params: {'p_order_id': orderId});
    return (added: (r['added'] as num).toInt(), skipped: (r['skipped'] as num).toInt());
  });
}
