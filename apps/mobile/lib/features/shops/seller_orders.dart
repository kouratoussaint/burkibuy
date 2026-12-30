import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../orders/data/orders_repository.dart' show Fulfillment;
import 'shops.dart';

/// Commandes d'un vendeur (lot V2) : il ne lit que celles de sa boutique, et chaque étape est contrôlée par la base.

enum SellerTab {
  all('all', 'Toutes'),
  toConfirm('to_confirm', 'À confirmer'),
  toPrepare('to_prepare', 'À préparer'),
  toDeliver('to_deliver', 'À livrer'),
  done('done', 'Terminées');

  const SellerTab(this.db, this.label);
  final String db;
  final String label;

  static SellerTab parse(Object? v) => values.firstWhere((t) => t.db == v, orElse: () => done);
}

class SellerOrderRow {
  const SellerOrderRow({
    required this.id,
    required this.number,
    required this.status,
    required this.tab,
    required this.fulfillment,
    required this.sellerDelivers,
    required this.totalFcfa,
    required this.createdAt,
    required this.customer,
    this.city,
    this.summary = '',
    this.actions = const {},
  });

  factory SellerOrderRow.fromJson(Map<String, dynamic> j) => SellerOrderRow(
    id: j['id'] as String,
    number: j['number'] as String,
    status: j['status'] as String,
    tab: SellerTab.parse(j['tab']),
    fulfillment: j['fulfillment'] == 'pickup' ? Fulfillment.pickup : Fulfillment.delivery,
    sellerDelivers: j['handed_by'] == 'seller',
    totalFcfa: (j['total_fcfa'] as num).toInt(),
    createdAt: DateTime.parse(j['created_at'] as String).toLocal(),
    customer: j['customer'] as String? ?? 'Client',
    city: j['city'] as String?,
    summary: j['summary'] as String? ?? '',
    actions: {for (final a in j['actions'] as List? ?? const []) a as String},
  );

  final String id;
  final String number;
  final String status;
  final SellerTab tab;
  final Fulfillment fulfillment;

  /// Le vendeur remet lui-même la commande ; sinon BurkiBuy la livre.
  final bool sellerDelivers;
  final int totalFcfa;
  final DateTime createdAt;
  final String customer;
  final String? city;
  final String summary;

  /// Étapes possibles, décidées par la base.
  final Set<String> actions;
}

class SellerOrders {
  const SellerOrders({this.items = const [], this.counts = const {}, this.oldestAt, this.alertHours = 6});

  factory SellerOrders.fromJson(Map<String, dynamic> j) => SellerOrders(
    items: [for (final o in (j['items'] as List).cast<Map<String, dynamic>>()) SellerOrderRow.fromJson(o)],
    counts: {for (final e in (j['counts'] as Map).entries) SellerTab.parse(e.key): (e.value as num).toInt()},
    oldestAt: j['oldest_at'] == null ? null : DateTime.parse(j['oldest_at'] as String).toLocal(),
    alertHours: (j['alert_hours'] as num?)?.toInt() ?? 6,
  );

  final List<SellerOrderRow> items;
  final Map<SellerTab, int> counts;

  /// Plus ancienne commande encore à confirmer.
  final DateTime? oldestAt;

  /// Délai de réponse avant l'alerte à BurkiBuy.
  final int alertHours;

  int get total => counts.values.fold(0, (n, v) => n + v);
  int count(SellerTab t) => t == SellerTab.all ? total : counts[t] ?? 0;
}

class SellerOrderItem {
  const SellerOrderItem({
    required this.name,
    required this.quantity,
    required this.totalFcfa,
    this.detail = '',
    this.thumb,
    this.available,
  });

  factory SellerOrderItem.fromJson(Map<String, dynamic> j) {
    final lines = (j['lines'] as List? ?? const []).cast<Map<String, dynamic>>();
    String label(Map<String, dynamic> l) =>
        [l['color_name'], l['size']].whereType<String>().where((x) => x.isNotEmpty).join(' ');
    return SellerOrderItem(
      name: j['name'] as String,
      quantity: (j['quantity'] as num).toInt(),
      totalFcfa: (j['total_fcfa'] as num).toInt(),
      detail: lines.length > 1
          ? [for (final l in lines) '${label(l)} × ${l['quantity']}'].join(', ')
          : [
              if (lines.isNotEmpty && label(lines.single).isNotEmpty) label(lines.single),
              '${j['quantity']}',
            ].join(', '),
      thumb: j['thumb'] as String?,
      available: (j['available'] as num?)?.toInt(),
    );
  }

  final String name;
  final int quantity;
  final int totalFcfa;

  /// Couleur, taille et quantité.
  final String detail;
  final String? thumb;

  /// Stock encore libre, tous modèles confondus ; vide si le stock n'est pas suivi.
  final int? available;
}

class SellerOrder {
  const SellerOrder({
    required this.id,
    required this.number,
    required this.status,
    required this.fulfillment,
    required this.sellerDelivers,
    required this.createdAt,
    required this.customer,
    required this.items,
    required this.itemsFcfa,
    this.codeFcfa = 0,
    required this.commissionFcfa,
    required this.earningsFcfa,
    this.confirmBefore,
    this.estimatedAt,
    this.phone,
    this.address = const {},
    this.note,
    this.totalFcfa = 0,
    this.discountFcfa = 0,
    this.balanceFcfa = 0,
    this.proofPending = false,
    this.proofFcfa,
    this.receivedConfirmedAt,
    this.cashConfirmed = false,
    this.releaseOnConfirm = true,
    this.returnDays = 7,
    this.handedAt,
    this.deliveryFeeFcfa = 0,
    this.offeredFcfa = 0,
    this.offeredByShop = false,
    this.dueFcfa = 0,
    this.commissionRate = 0,
    this.actions = const {},
    this.cancelReason,
    this.steps = const {},
  });

  factory SellerOrder.fromJson(Map<String, dynamic> j) {
    final money = j['money'] as Map;
    DateTime? at(String k) => j[k] == null ? null : DateTime.parse(j[k] as String).toLocal();
    return SellerOrder(
      id: j['id'] as String,
      number: j['number'] as String,
      status: j['status'] as String,
      fulfillment: j['fulfillment'] == 'pickup' ? Fulfillment.pickup : Fulfillment.delivery,
      sellerDelivers: j['handed_by'] == 'seller',
      createdAt: at('created_at')!,
      confirmBefore: at('confirm_before'),
      estimatedAt: at('estimated_at'),
      customer: j['customer'] as String? ?? 'Client',
      phone: j['phone'] as String?,
      address: Map<String, dynamic>.from(j['address'] as Map? ?? const {}),
      note: j['note'] as String?,
      totalFcfa: (j['total_fcfa'] as num).toInt(),
      discountFcfa: (j['discount_fcfa'] as num? ?? 0).toInt(),
      balanceFcfa: (j['balance_fcfa'] as num).toInt(),
      proofPending: j['proof_pending'] as bool? ?? false,
      proofFcfa: (j['proof_fcfa'] as num?)?.toInt(),
      receivedConfirmedAt: j['received_confirmed_at'] == null
          ? null
          : DateTime.parse(j['received_confirmed_at'] as String).toLocal(),
      cashConfirmed: j['cash_confirmed'] as bool? ?? false,
      releaseOnConfirm: j['release_on_confirm'] as bool? ?? true,
      returnDays: (j['return_days'] as num?)?.toInt() ?? 7,
      handedAt: j['handed_at'] == null ? null : DateTime.parse(j['handed_at'] as String).toLocal(),
      itemsFcfa: (money['items_fcfa'] as num).toInt(),
      codeFcfa: (money['code_fcfa'] as num? ?? 0).toInt(),
      offeredFcfa: (money['offered_fcfa'] as num? ?? 0).toInt(),
      offeredByShop: money['offered_by'] == 'shop',
      deliveryFeeFcfa: (j['delivery_fee_fcfa'] as num? ?? 0).toInt(),
      dueFcfa: (j['due_fcfa'] as num? ?? j['total_fcfa'] as num).toInt(),
      commissionRate: money['commission_rate'] as num? ?? 0,
      commissionFcfa: (money['commission_fcfa'] as num).toInt(),
      earningsFcfa: (money['earnings_fcfa'] as num).toInt(),
      actions: {for (final a in (j['actions'] as List)) a as String},
      cancelReason: j['cancel_reason'] as String?,
      steps: {
        for (final e in (j['steps'] as Map).entries) e.key as String: DateTime.parse(e.value as String).toLocal(),
      },
      items: [for (final i in (j['items'] as List).cast<Map<String, dynamic>>()) SellerOrderItem.fromJson(i)],
    );
  }

  final String id;
  final String number;
  final String status;
  final Fulfillment fulfillment;
  final bool sellerDelivers;
  final DateTime createdAt;
  final DateTime? confirmBefore;
  final DateTime? estimatedAt;
  final String customer;

  /// Numéro du client, tant qu'il sert à cette commande.
  final String? phone;
  final Map<String, dynamic> address;
  final String? note;
  final int totalFcfa;
  final int discountFcfa;
  final int balanceFcfa;

  /// Paiement mobile du client en cours de vérification par BurkiBuy.
  final bool proofPending;

  /// Montant de la capture en vérification pour cette commande (sa partie seulement).
  final int? proofFcfa;

  /// Le client a touché « J'ai bien reçu ».
  final DateTime? receivedConfirmedAt;

  /// Espèces reçues par le vendeur, confirmées par le client.
  final bool cashConfirmed;

  /// Argent disponible dès la confirmation du client (réglage de la console).
  final bool releaseOnConfirm;
  final int returnDays;

  /// Remise au client.
  final DateTime? handedAt;

  /// Articles, votre code de réduction déjà déduit ([codeFcfa]).
  final int itemsFcfa;
  final int codeFcfa;

  /// Livraison, payée au livreur : hors de l'argent du vendeur.
  final int deliveryFeeFcfa;

  /// Livraison offerte au client : frais du livreur, à la charge de la boutique ou de BurkiBuy.
  final int offeredFcfa;
  final bool offeredByShop;

  /// À payer pour cette commande, sans la livraison.
  final int dueFcfa;
  final num commissionRate;
  final int commissionFcfa;
  final int earningsFcfa;

  /// confirm, refuse, ready, depart, deliver, absent.
  final Set<String> actions;
  final String? cancelReason;
  final Map<String, DateTime> steps;
  final List<SellerOrderItem> items;

  bool can(String action) => actions.contains(action);
}

/// Toutes les commandes de ma boutique (200 au plus), avec les nombres par étape.
final sellerOrdersProvider = FutureProvider.autoDispose<SellerOrders>(
  (ref) => ref.watch(shopsRepositoryProvider).orders(),
  retry: (_, _) => null,
);

final sellerOrderProvider = FutureProvider.autoDispose.family<SellerOrder, String>(
  (ref, id) => ref.watch(shopsRepositoryProvider).order(id),
  retry: (_, _) => null,
);
