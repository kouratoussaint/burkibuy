import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/supabase/providers.dart';
import '../seller_money.dart';
import '../shops.dart';

/// Retraits des vendeurs dans la console Android (lot V3) : mêmes fonctions que la console Web, droit
/// « shops.payouts » contrôlé par la base.

int _int(Object? v) => (v as num?)?.toInt() ?? 0;

typedef PayoutShop = ({String id, String name, String city, String? logoPath});

PayoutShop _shop(Map<String, dynamic> j) => (
  id: j['id'] as String,
  name: j['name'] as String,
  city: j['city'] as String? ?? '',
  logoPath: j['logo_path'] as String?,
);

typedef PayoutRow = ({SellerPayout payout, PayoutShop shop});
typedef Debtor = ({PayoutShop shop, int debtFcfa, bool blocked, bool warned});
typedef PendingSettlement = ({
  String id,
  PayoutShop shop,
  String method,
  int amountFcfa,
  String imagePath,
  DateTime createdAt,
});

int payoutTotal(Map<String, int>? counts) => ['requested', 'paid', 'refused'].fold(0, (n, k) => n + (counts?[k] ?? 0));

const payoutFilters = [('all', 'Tous'), ('requested', 'À envoyer'), ('paid', 'Envoyés'), ('refused', 'Refusés')];

class AdminPayouts {
  const AdminPayouts({
    this.counts = const {},
    this.dueFcfa = 0,
    this.delayHours = 24,
    this.debtLimitFcfa = 0,
    this.items = const [],
    this.debtors = const [],
    this.settlements = const [],
  });

  factory AdminPayouts.fromJson(Map<String, dynamic> j) {
    List<Map<String, dynamic>> list(String k) => (j[k] as List? ?? const []).cast<Map<String, dynamic>>();
    return AdminPayouts(
      counts: {for (final e in (j['counts'] as Map).entries) e.key as String: _int(e.value)},
      dueFcfa: _int(j['due_fcfa']),
      delayHours: _int(j['delay_hours']),
      debtLimitFcfa: _int(j['debt_limit_fcfa']),
      items: [
        for (final i in list('items'))
          (payout: SellerPayout.fromJson(i), shop: _shop(i['shop'] as Map<String, dynamic>)),
      ],
      debtors: [
        for (final d in list('debtors'))
          (shop: _shop(d), debtFcfa: _int(d['debt_fcfa']), blocked: d['blocked'] == true, warned: d['warned'] == true),
      ],
      settlements: [
        for (final s in list('settlements'))
          (
            id: s['id'] as String,
            shop: _shop(s['shop'] as Map<String, dynamic>),
            method: s['method'] as String,
            amountFcfa: _int(s['amount_fcfa']),
            imagePath: s['image_path'] as String,
            createdAt: DateTime.parse(s['created_at'] as String).toLocal(),
          ),
      ],
    );
  }

  final Map<String, int> counts;
  final int dueFcfa;
  final int delayHours;
  final int debtLimitFcfa;
  final List<PayoutRow> items;

  /// Vendeurs qui doivent de l'argent à BurkiBuy.
  final List<Debtor> debtors;

  /// Captures de règlement à vérifier.
  final List<PendingSettlement> settlements;
}

typedef PayoutLine = ({String kind, String? orderNumber, int amountFcfa, bool cash});

class AdminPayout {
  const AdminPayout({
    required this.payout,
    required this.shop,
    this.lines = const [],
    this.carriedFcfa = 0,
    this.leftFcfa = 0,
    this.ownShop = false,
    this.canVerify = false,
    this.identity = const [],
    this.proofPath,
    this.decidedBy,
  });

  factory AdminPayout.fromJson(Map<String, dynamic> j) => AdminPayout(
    payout: SellerPayout.fromJson(j),
    shop: _shop(j['shop'] as Map<String, dynamic>),
    lines: [
      for (final l in (j['lines'] as List? ?? const []).cast<Map<String, dynamic>>())
        (
          kind: l['kind'] as String,
          orderNumber: l['order_number'] as String?,
          amountFcfa: _int(l['amount_fcfa']),
          cash: l['cash'] == true,
        ),
    ],
    carriedFcfa: _int(j['carried_fcfa']),
    leftFcfa: _int(j['left_fcfa']),
    ownShop: j['own_shop'] == true,
    canVerify: j['can_verify'] == true,
    identity: [
      for (final d in (j['identity'] as List? ?? const []).cast<Map<String, dynamic>>())
        (id: d['id'] as String, label: d['kind'] == 'id_front' ? 'Recto' : 'Verso'),
    ],
    proofPath: j['proof_path'] as String?,
    decidedBy: j['decided_by'] as String?,
  );

  final SellerPayout payout;
  final PayoutShop shop;

  /// Ventes et retenues depuis le retrait précédent.
  final List<PayoutLine> lines;

  /// Solde d'avant ces lignes ; négatif : somme déjà due.
  final int carriedFcfa;

  /// Ce qui reste au vendeur après ce retrait.
  final int leftFcfa;
  final bool ownShop;
  final bool canVerify;
  final List<({String id, String label})> identity;
  final String? proofPath;
  final String? decidedBy;
}

class PayoutsAdminRepository {
  PayoutsAdminRepository(this._client);

  final SupabaseClient _client;

  Future<AdminPayouts> list(String status) => shopGuard(
    () async =>
        AdminPayouts.fromJson(await _client.rpc<Map<String, dynamic>>('admin_payouts', params: {'p_status': status})),
  );

  Future<AdminPayout> payout(String id) => shopGuard(
    () async => AdminPayout.fromJson(await _client.rpc<Map<String, dynamic>>('admin_payout', params: {'p_id': id})),
  );

  Future<void> pay(String id, {required String shopId, required String reference, PickedPhoto? proof}) =>
      shopGuard(() async {
        final bucket = _client.storage.from(SellerMoneyRepository.paymentsBucket);
        String? path;
        if (proof != null) {
          path = '$shopId/${randomFileId()}.${proof.extension}';
          await bucket.uploadBinary(path, proof.bytes, fileOptions: FileOptions(contentType: proof.contentType));
        }
        await _client.rpc<dynamic>(
          'admin_pay_payout',
          params: {'p_id': id, 'p_reference': reference, 'p_proof_path': path},
        );
      });

  Future<void> refuse(String id, String reason) =>
      shopGuard(() => _client.rpc<dynamic>('admin_refuse_payout', params: {'p_id': id, 'p_reason': reason}));

  Future<void> decideSettlement(String id, {required bool accept, int? amountFcfa, String? reason}) => shopGuard(
    () => _client.rpc<dynamic>(
      'admin_decide_settlement',
      params: {'p_id': id, 'p_accept': accept, 'p_amount_fcfa': amountFcfa, 'p_reason': reason},
    ),
  );

  /// Lien temporaire (10 min) vers une capture.
  Future<String> signedUrl(String path) =>
      shopGuard(() => _client.storage.from(SellerMoneyRepository.paymentsBucket).createSignedUrl(path, 600));
}

Duration? _noRetry(int count, Object error) => null;

final payoutsAdminRepositoryProvider = Provider<PayoutsAdminRepository>(
  (ref) => PayoutsAdminRepository(ref.watch(supabaseClientProvider)),
);

final adminPayoutsProvider = FutureProvider.autoDispose.family<AdminPayouts, String>(
  (ref, status) => ref.watch(payoutsAdminRepositoryProvider).list(status),
  retry: _noRetry,
);

final adminPayoutProvider = FutureProvider.autoDispose.family<AdminPayout, String>(
  (ref, id) => ref.watch(payoutsAdminRepositoryProvider).payout(id),
  retry: _noRetry,
);

final settlementImageProvider = FutureProvider.autoDispose.family<String, String>(
  (ref, path) => ref.watch(payoutsAdminRepositoryProvider).signedUrl(path),
  retry: _noRetry,
);

/// « Reste 2 h 10 », « Reste 45 min » ou « En retard ».
String timeLeft(DateTime due, {DateTime? now}) {
  final d = due.difference(now ?? DateTime.now());
  if (d.isNegative) return 'En retard';
  if (d.inHours == 0) return 'Reste ${d.inMinutes} min';
  final m = d.inMinutes.remainder(60);
  return 'Reste ${d.inHours} h${m == 0 ? '' : ' ${m.toString().padLeft(2, '0')}'}';
}
