import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/supabase/providers.dart';
import '../catalog/data/catalog_repository.dart';

/// Retours et centre d'aide (lot 10.7).

const returnReasons = {
  'defective': 'Article défectueux',
  'not_conforming': 'Article non conforme (modèle, couleur, taille)',
  'size': 'La taille ne convient pas',
};
const returnWishes = {'exchange': 'Échange', 'refund': 'Remboursement'};

/// Étape d'un retour, calculée par la base (B11).
enum ReturnStage {
  /// Le vendeur répond.
  shop,

  /// BurkiBuy tranche.
  team,

  /// Refusé par le vendeur, le client peut encore demander l'avis de BurkiBuy.
  refused,
  toReceive,
  toRefund,
  toExchange,
  rejected,
  closed;

  static ReturnStage parse(String s) => switch (s) {
    'shop' => shop,
    'refused' => refused,
    'to_receive' => toReceive,
    'to_refund' => toRefund,
    'to_exchange' => toExchange,
    'rejected' => rejected,
    'closed' => closed,
    _ => team,
  };

  /// Retour accepté, pas encore terminé.
  bool get active => this == toReceive || this == toRefund || this == toExchange;
  bool get finished => this == rejected || this == closed;
}

/// Ce que chacun a écrit : client, shop ou team.
typedef ReturnMessage = ({String author, String? body, String? photo, DateTime at});

class ReturnInfo {
  const ReturnInfo({
    required this.id,
    required this.orderId,
    required this.orderItemId,
    required this.orderNumber,
    required this.stage,
    required this.reason,
    required this.wish,
    required this.createdAt,
    required this.itemName,
    this.shopName = 'BurkiBuy',
    this.shopCity,
    this.shopIsPlatform = false,
    this.options,
    this.thumb,
    this.totalFcfa = 0,
    this.refundFcfa = 0,
    this.refundByShop = false,
    this.refundRef,
    this.clientPays = true,
    this.why,
    this.note,
    this.decidedByTeam = false,
    this.dueAt,
    this.contestUntil,
    this.decidedAt,
    this.receivedAt,
    this.closedAt,
    this.deliveredAt,
    this.customer,
    this.customerId,
    this.phone,
    this.thread = const [],
  });

  factory ReturnInfo.fromJson(Map<String, dynamic> j) {
    DateTime? date(String k) => j[k] == null ? null : DateTime.parse(j[k] as String);
    final shop = j['shop'] as Map<String, dynamic>;
    final item = j['item'] as Map<String, dynamic>;
    return ReturnInfo(
      id: j['id'] as String,
      orderId: j['order_id'] as String,
      orderItemId: j['order_item_id'] as String,
      orderNumber: j['order_number'] as String,
      stage: ReturnStage.parse(j['stage'] as String),
      reason: j['reason'] as String,
      wish: j['wish'] as String,
      createdAt: DateTime.parse(j['created_at'] as String),
      itemName: item['name'] as String? ?? 'Article',
      options: item['options'] as String?,
      thumb: item['thumb'] as String?,
      totalFcfa: (item['total_fcfa'] as num?)?.toInt() ?? 0,
      shopName: shop['name'] as String? ?? 'BurkiBuy',
      shopCity: shop['city'] as String?,
      shopIsPlatform: shop['is_platform'] == true,
      refundFcfa: (j['refund_fcfa'] as num?)?.toInt() ?? 0,
      refundByShop: j['refund_by'] == 'shop',
      refundRef: j['refund_ref'] as String?,
      clientPays: j['client_pays'] != false,
      why: j['why'] as String?,
      note: j['note'] as String?,
      decidedByTeam: j['decided_by'] == 'team',
      dueAt: date('due_at'),
      contestUntil: date('contest_until'),
      decidedAt: date('decided_at'),
      receivedAt: date('received_at'),
      closedAt: date('closed_at'),
      deliveredAt: date('delivered_at'),
      customer: j['customer'] as String?,
      customerId: j['customer_id'] as String?,
      phone: j['phone'] as String?,
      thread: [
        for (final m in (j['thread'] as List? ?? const []).cast<Map<String, dynamic>>())
          (
            author: m['author'] as String,
            body: m['body'] as String?,
            photo: m['photo'] as String?,
            at: DateTime.parse(m['at'] as String),
          ),
      ],
    );
  }

  final String id;
  final String orderId;
  final String orderItemId;
  final String orderNumber;
  final ReturnStage stage;
  final String reason;
  final String wish;
  final DateTime createdAt;
  final String itemName;
  final String? options;
  final String? thumb;
  final int totalFcfa;
  final String shopName;
  final String? shopCity;
  final bool shopIsPlatform;

  /// Somme à rembourser, par le vendeur (payé en espèces) ou par BurkiBuy.
  final int refundFcfa;
  final bool refundByShop;
  final String? refundRef;
  final bool clientPays;

  /// Pourquoi BurkiBuy tranche : no_answer, contest ou problem.
  final String? why;
  final String? note;
  final bool decidedByTeam;
  final DateTime? dueAt;
  final DateTime? contestUntil;
  final DateTime? decidedAt;
  final DateTime? receivedAt;
  final DateTime? closedAt;
  final DateTime? deliveredAt;
  final String? customer;
  final String? customerId;
  final String? phone;
  final List<ReturnMessage> thread;

  bool get refund => wish == 'refund';
}

/// Retours d'un onglet, avec le nombre de chaque onglet.
class ReturnList {
  const ReturnList({this.items = const [], this.counts = const {}, this.sellerHours = 48});

  factory ReturnList.fromJson(Map<String, dynamic> j) => ReturnList(
    items: [for (final r in (j['items'] as List).cast<Map<String, dynamic>>()) ReturnInfo.fromJson(r)],
    counts: {for (final e in (j['counts'] as Map).entries) e.key as String: (e.value as num).toInt()},
    sellerHours: (j['seller_hours'] as num?)?.toInt() ?? 48,
  );

  final List<ReturnInfo> items;
  final Map<String, int> counts;
  final int sellerHours;

  int count(String tab) => counts[tab] ?? 0;
  int get total => counts.values.fold(0, (n, v) => n + v);
}

typedef FaqEntry = ({String q, String a});

class ReturnsRepository {
  ReturnsRepository(this._client);

  final SupabaseClient _client;
  static const bucket = 'return-photos';

  Future<T> _guard<T>(Future<T> Function() op) async {
    try {
      return await op();
    } catch (e) {
      throw mapCatalogError(e);
    }
  }

  Future<List<ReturnInfo>> forOrder(String orderId) => mine(orderId: orderId);

  /// Retours du client connecté.
  Future<List<ReturnInfo>> mine({String? orderId}) => _guard(() async {
    final rows = await _client.rpc<List<dynamic>>('my_returns', params: {'p_order_id': orderId});
    return [for (final r in rows.cast<Map<String, dynamic>>()) ReturnInfo.fromJson(r)];
  });

  /// Photo dans le dossier de la commande ; rend son chemin.
  Future<String> _upload(String orderId, Uint8List photo, String extension) async {
    final id = List.generate(16, (_) => Random.secure().nextInt(16).toRadixString(16)).join();
    final png = extension == 'png';
    final path = '$orderId/$id.${png ? 'png' : 'jpg'}';
    await _client.storage
        .from(bucket)
        .uploadBinary(path, photo, fileOptions: FileOptions(contentType: png ? 'image/png' : 'image/jpeg'));
    return path;
  }

  Future<void> create({
    required String orderId,
    required String orderItemId,
    required String reason,
    required String wish,
    String? description,
    Uint8List? photo,
    String photoExtension = 'jpg',
  }) => _guard(() async {
    final path = photo == null ? null : await _upload(orderId, photo, photoExtension);
    await _client.rpc<dynamic>(
      'create_return_request',
      params: {
        'p_order_item_id': orderItemId,
        'p_reason': reason,
        'p_wish': wish,
        'p_description': description,
        'p_photo_path': path,
      },
    );
  });

  /// Le client conteste le refus du vendeur.
  Future<void> contest(ReturnInfo r, String note, {Uint8List? photo, String photoExtension = 'jpg'}) =>
      _guard(() async {
        final path = photo == null ? null : await _upload(r.orderId, photo, photoExtension);
        await _client.rpc<dynamic>('contest_return', params: {'p_id': r.id, 'p_note': note, 'p_photo_path': path});
      });

  /// Retours de ma boutique : to_answer, open, done ou all.
  Future<ReturnList> shop({String tab = 'all'}) => _guard(
    () async => ReturnList.fromJson(
      await _client.rpc<Map<String, dynamic>>('my_shop_returns', params: {'p_filter': tab, 'p_limit': 200}),
    ),
  );

  Future<ReturnInfo> shopReturn(String id) => _guard(
    () async => ReturnInfo.fromJson(await _client.rpc<Map<String, dynamic>>('my_shop_return', params: {'p_id': id})),
  );

  Future<void> answer(String id, {required bool accept, required String note}) =>
      _guard(() => _client.rpc<dynamic>('answer_return', params: {'p_id': id, 'p_accept': accept, 'p_note': note}));

  /// received, refunded, exchanged ou problem.
  Future<void> step(String id, String step, {String? note, bool restock = false}) => _guard(
    () =>
        _client.rpc<dynamic>('return_step', params: {'p_id': id, 'p_step': step, 'p_note': note, 'p_restock': restock}),
  );

  /// File de l'équipe : to_decide, at_shops, to_finish ou done.
  Future<ReturnList> team(String tab) => _guard(
    () async => ReturnList.fromJson(
      await _client.rpc<Map<String, dynamic>>('admin_returns', params: {'p_filter': tab, 'p_limit': 200}),
    ),
  );

  Future<void> decide(String id, {required bool accept, required String note}) => _guard(
    () => _client.rpc<dynamic>(
      'decide_return_request',
      params: {'p_id': id, 'p_status': accept ? 'accepted' : 'rejected', 'p_note': note},
    ),
  );

  Future<String> signedUrl(String path) => _guard(() async => _client.storage.from(bucket).createSignedUrl(path, 600));

  Future<List<FaqEntry>> faq() => _guard(() async {
    final r = await _client.from('app_settings').select('value').eq('key', 'help.faq').maybeSingle();
    final v = r?['value'];
    if (v is! List) return const <FaqEntry>[];
    return [
      for (final e in v)
        if (e is Map && e['q'] is String && e['a'] is String) (q: e['q'] as String, a: e['a'] as String),
    ];
  });

  Future<void> saveFaq(List<FaqEntry> entries) => _guard(
    () async => _client.rpc<dynamic>(
      'admin_update_settings',
      params: {
        'p_values': {
          'help.faq': [
            for (final e in entries) {'q': e.q, 'a': e.a},
          ],
        },
      },
    ),
  );
}

final returnsRepositoryProvider = Provider<ReturnsRepository>(
  (ref) => ReturnsRepository(ref.watch(supabaseClientProvider)),
);

final orderReturnsProvider = FutureProvider.autoDispose.family<List<ReturnInfo>, String>((ref, orderId) async {
  try {
    return await ref.watch(returnsRepositoryProvider).forOrder(orderId);
  } catch (_) {
    return const <ReturnInfo>[];
  }
});

/// Retours du client connecté, toutes commandes confondues.
final myReturnsProvider = FutureProvider.autoDispose<List<ReturnInfo>>((ref) async {
  if (ref.watch(currentUserIdProvider) == null) return const [];
  return ref.watch(returnsRepositoryProvider).mine();
}, retry: (_, _) => null);

/// Retours de ma boutique.
final shopReturnsProvider = FutureProvider.autoDispose<ReturnList>(
  (ref) => ref.watch(returnsRepositoryProvider).shop(),
  retry: (_, _) => null,
);
final shopReturnProvider = FutureProvider.autoDispose.family<ReturnInfo, String>(
  (ref, id) => ref.watch(returnsRepositoryProvider).shopReturn(id),
  retry: (_, _) => null,
);

/// File des retours de l'équipe.
final teamReturnsProvider = FutureProvider.autoDispose.family<ReturnList, String>(
  (ref, tab) => ref.watch(returnsRepositoryProvider).team(tab),
  retry: (_, _) => null,
);

final faqProvider = FutureProvider.autoDispose<List<FaqEntry>>((ref) => ref.watch(returnsRepositoryProvider).faq());
