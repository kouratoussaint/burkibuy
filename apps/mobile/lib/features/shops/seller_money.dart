import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/supabase/providers.dart';
import 'shops.dart';

/// Argent d'un vendeur (lot V3) : solde, mouvements, demandes de retrait, somme due à BurkiBuy. Tous les montants
/// viennent de la base ; l'application n'en calcule aucun.

int _int(Object? v) => (v as num?)?.toInt() ?? 0;
DateTime? _date(Object? v) => DateTime.tryParse(v as String? ?? '')?.toLocal();

String moneyMethodLabel(String code) => code == 'orange_money' ? 'Orange Money' : 'Moov Money';

/// « 70 00 00 01 » à partir de +22670000001.
String localPhone(String e164) {
  final d = e164.replaceAll(RegExp(r'\D'), '');
  final l = d.startsWith('226') && d.length == 11 ? d.substring(3) : d;
  return l.length == 8 ? [for (var i = 0; i < 8; i += 2) l.substring(i, i + 2)].join(' ') : e164;
}

/// Compte mobile money où le vendeur reçoit son argent.
typedef PayoutAccount = ({String method, String phone, String holder});

class SellerPayout {
  const SellerPayout({
    required this.id,
    required this.number,
    required this.amountFcfa,
    required this.method,
    required this.phone,
    required this.holder,
    required this.status,
    required this.requestedAt,
    required this.dueAt,
    this.decidedAt,
    this.reference,
    this.reason,
    this.canCancel = false,
  });

  factory SellerPayout.fromJson(Map<String, dynamic> j) => SellerPayout(
    id: j['id'] as String,
    number: j['number'] as String,
    amountFcfa: _int(j['amount_fcfa']),
    method: j['method'] as String,
    phone: j['phone'] as String,
    holder: j['holder'] as String,
    status: j['status'] as String,
    requestedAt: _date(j['requested_at'])!,
    dueAt: _date(j['due_at'])!,
    decidedAt: _date(j['decided_at']),
    reference: j['reference'] as String?,
    reason: j['reason'] as String?,
    canCancel: j['can_cancel'] == true,
  );

  final String id;
  final String number;
  final int amountFcfa;
  final String method;
  final String phone;
  final String holder;

  /// requested, paid, refused ou cancelled.
  final String status;
  final DateTime requestedAt;
  final DateTime dueAt;
  final DateTime? decidedAt;
  final String? reference;
  final String? reason;
  final bool canCancel;

  bool get open => status == 'requested';
}

class MoneyMovement {
  const MoneyMovement({
    this.id = 0,
    this.title,
    this.payoutMethod,
    this.payoutStatus,
    required this.kind,
    required this.amountFcfa,
    required this.createdAt,
    this.cashFcfa = 0,
    this.orderId,
    this.orderNumber,
    this.payoutNumber,
    this.availableAt,
    this.heldByReturn = false,
    this.awaitingClient = false,
  });

  factory MoneyMovement.fromJson(Map<String, dynamic> j) => MoneyMovement(
    id: _int(j['id']),
    title: j['title'] as String?,
    payoutMethod: j['payout_method'] as String?,
    payoutStatus: j['payout_status'] as String?,
    kind: j['kind'] as String,
    amountFcfa: _int(j['amount_fcfa']),
    createdAt: _date(j['created_at'])!,
    cashFcfa: _int(j['cash_fcfa']),
    orderId: j['order_id'] as String?,
    orderNumber: j['order_number'] as String?,
    payoutNumber: j['payout_number'] as String?,
    availableAt: _date(j['available_at']),
    heldByReturn: j['held_by_return'] == true,
    awaitingClient: j['awaiting_client'] == true,
  );

  final int id;

  /// Noms des articles de la commande.
  final String? title;
  final String? payoutMethod;

  /// requested, paid, refused ou cancelled.
  final String? payoutStatus;

  /// order, return, correction, payout, payout_back ou settlement.
  final String kind;
  final int amountFcfa;
  final DateTime createdAt;

  /// Espèces gardées par le vendeur sur cette vente.
  final int cashFcfa;
  final String? orderId;
  final String? orderNumber;
  final String? payoutNumber;

  /// Date où l'argent devient disponible, s'il ne l'est pas encore.
  final DateTime? availableAt;
  final bool heldByReturn;

  /// Disponible dès que le client confirme la réception.
  final bool awaitingClient;
}

typedef MoneyMonth = ({DateTime from, int salesFcfa, int commissionFcfa, int earningsFcfa});

/// Frais de livraison payés par les clients dans le mois : pour le livreur, hors de l'argent du vendeur.
typedef CourierFees = ({int fcfa, int count});
typedef DebtReason = ({int cashFcfa, int commissionFcfa, int otherFcfa});
typedef Settlement = ({int amountFcfa, String method, String status, String? reason, DateTime createdAt});

class SellerMoney {
  const SellerMoney({
    this.availableFcfa = 0,
    this.paidFcfa = 0,
    this.pendingFcfa = 0,
    this.debtFcfa = 0,
    this.debtLimitFcfa = 0,
    this.debtWarning = false,
    this.blocked = false,
    this.autoReopen = true,
    this.minAmountFcfa = 5000,
    this.delayHours = 24,
    this.returnDays = 7,
    this.releaseOnConfirm = true,
    this.commissionRate = 0,
    this.identityNeeded = false,
    this.accounts = const [],
    this.payout,
    this.settlement,
    this.debtReason = (cashFcfa: 0, commissionFcfa: 0, otherFcfa: 0),
    required this.month,
    this.courier = (fcfa: 0, count: 0),
    this.movements = const [],
  });

  factory SellerMoney.fromJson(Map<String, dynamic> j) {
    final month = j['month'] as Map<String, dynamic>;
    final why = j['debt_reason'] as Map<String, dynamic>? ?? const {};
    final settlement = j['settlement'] as Map<String, dynamic>?;
    return SellerMoney(
      availableFcfa: _int(j['available_fcfa']),
      paidFcfa: _int(j['paid_fcfa']),
      pendingFcfa: _int(j['pending_fcfa']),
      debtFcfa: _int(j['debt_fcfa']),
      debtLimitFcfa: _int(j['debt_limit_fcfa']),
      debtWarning: j['debt_warning'] == true,
      blocked: j['blocked'] == true,
      autoReopen: j['auto_reopen'] != false,
      minAmountFcfa: _int(j['min_amount_fcfa']),
      delayHours: _int(j['delay_hours']),
      returnDays: _int(j['return_days']),
      releaseOnConfirm: j['release_on_confirm'] != false,
      commissionRate: j['commission_rate'] as num? ?? 0,
      identityNeeded: j['identity_needed'] == true,
      accounts: [
        for (final a in (j['accounts'] as List? ?? const []).cast<Map<String, dynamic>>())
          (method: a['method'] as String, phone: a['phone'] as String, holder: a['holder'] as String),
      ],
      payout: j['payout'] == null ? null : SellerPayout.fromJson(j['payout'] as Map<String, dynamic>),
      settlement: settlement == null
          ? null
          : (
              amountFcfa: _int(settlement['amount_fcfa']),
              method: settlement['method'] as String,
              status: settlement['status'] as String,
              reason: settlement['reason'] as String?,
              createdAt: _date(settlement['created_at'])!,
            ),
      debtReason: (
        cashFcfa: _int(why['cash_fcfa']),
        commissionFcfa: _int(why['commission_fcfa']),
        otherFcfa: _int(why['other_fcfa']),
      ),
      month: (
        from: DateTime.parse(month['from'] as String),
        salesFcfa: _int(month['sales_fcfa']),
        commissionFcfa: _int(month['commission_fcfa']),
        earningsFcfa: _int(month['earnings_fcfa']),
      ),
      courier: (fcfa: _int((j['courier'] as Map?)?['fcfa']), count: _int((j['courier'] as Map?)?['count'])),
      movements: [
        for (final m in (j['movements'] as List? ?? const []).cast<Map<String, dynamic>>()) MoneyMovement.fromJson(m),
      ],
    );
  }

  final int availableFcfa;

  /// Déjà retiré depuis l'ouverture.
  final int paidFcfa;
  final int pendingFcfa;
  final int debtFcfa;

  /// 0 : pas de blocage automatique.
  final int debtLimitFcfa;
  final bool debtWarning;
  final bool blocked;

  /// Rouvre dès le règlement vérifié ; sinon, une personne de BurkiBuy la rouvre.
  final bool autoReopen;
  final int minAmountFcfa;
  final int delayHours;
  final int returnDays;

  /// Argent disponible dès que le client confirme la réception (réglage de la console).
  final bool releaseOnConfirm;
  final num commissionRate;

  /// Pièce d'identité à envoyer avant le premier retrait.
  final bool identityNeeded;
  final List<PayoutAccount> accounts;

  /// Demande en cours.
  final SellerPayout? payout;

  /// Dernière capture envoyée pour régler la somme due.
  final Settlement? settlement;
  final DebtReason debtReason;
  final MoneyMonth month;
  final CourierFees courier;
  final List<MoneyMovement> movements;

  bool get canRequest => payout == null && availableFcfa >= minAmountFcfa && availableFcfa > 0;
}

class SellerMoneyRepository {
  SellerMoneyRepository(this._client);

  final SupabaseClient _client;
  static const paymentsBucket = 'shop-payments';

  Future<SellerMoney> money() =>
      shopGuard(() async => SellerMoney.fromJson(await _client.rpc<Map<String, dynamic>>('my_shop_money')));

  Future<List<SellerPayout>> payouts() => shopGuard(() async {
    final rows = await _client.rpc<List<dynamic>>('my_shop_payouts');
    return [for (final r in rows.cast<Map<String, dynamic>>()) SellerPayout.fromJson(r)];
  });

  Future<void> request({
    required int amountFcfa,
    required String method,
    required String phone,
    required String holder,
  }) => shopGuard(
    () => _client.rpc<dynamic>(
      'request_shop_payout',
      params: {'p_amount_fcfa': amountFcfa, 'p_method': method, 'p_phone': phone, 'p_holder': holder},
    ),
  );

  Future<void> cancel(String id) => shopGuard(() => _client.rpc<dynamic>('cancel_shop_payout', params: {'p_id': id}));

  /// Dépose [files] dans le dossier de la boutique, puis appelle [then] ; les fichiers sont retirés s'il échoue.
  Future<void> _send(
    String bucketName,
    String shopId,
    List<PickedPhoto> files,
    Future<void> Function(List<String> paths) then,
  ) => shopGuard(() async {
    final bucket = _client.storage.from(bucketName);
    final sent = <String>[];
    try {
      for (final f in files) {
        final path = '$shopId/${randomFileId()}.${f.extension}';
        await bucket.uploadBinary(path, f.bytes, fileOptions: FileOptions(contentType: f.contentType));
        sent.add(path);
      }
      await then(sent);
    } catch (_) {
      if (sent.isNotEmpty) await bucket.remove(sent).catchError((_) => <FileObject>[]);
      rethrow;
    }
  });

  Future<void> saveIdentity(String shopId, PickedPhoto front, PickedPhoto back) => _send(
    ShopsRepository.documentsBucket,
    shopId,
    [front, back],
    (p) => _client.rpc<dynamic>('save_shop_identity', params: {'p_front': p[0], 'p_back': p[1]}),
  );

  Future<void> settle(String shopId, {required int amountFcfa, required String method, required PickedPhoto proof}) =>
      _send(
        paymentsBucket,
        shopId,
        [proof],
        (p) => _client.rpc<dynamic>(
          'submit_shop_settlement',
          params: {'p_amount_fcfa': amountFcfa, 'p_method': method, 'p_image_path': p.single},
        ),
      );
}

Duration? _noRetry(int count, Object error) => null;

final sellerMoneyRepositoryProvider = Provider<SellerMoneyRepository>(
  (ref) => SellerMoneyRepository(ref.watch(supabaseClientProvider)),
);

final sellerMoneyProvider = FutureProvider.autoDispose<SellerMoney>(
  (ref) => ref.watch(sellerMoneyRepositoryProvider).money(),
  retry: _noRetry,
);

final sellerPayoutsProvider = FutureProvider.autoDispose<List<SellerPayout>>(
  (ref) => ref.watch(sellerMoneyRepositoryProvider).payouts(),
  retry: _noRetry,
);
