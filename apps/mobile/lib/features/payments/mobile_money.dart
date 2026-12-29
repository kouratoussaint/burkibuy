import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/supabase/providers.dart';
import '../catalog/data/catalog_repository.dart';

/// Paiement mobile par capture (lot 10.5, D25-D26) : données et accès serveur.

/// Moyen de paiement mobile réglé par la boutique.
class MobileMoneyMethod {
  const MobileMoneyMethod({required this.code, required this.enabled, required this.number, this.holder, this.ussd});

  factory MobileMoneyMethod.fromJson(String code, Map<String, dynamic> j) => MobileMoneyMethod(
    code: code,
    enabled: j['enabled'] as bool? ?? false,
    number: j['number'] as String? ?? '',
    holder: j['holder'] as String?,
    ussd: j['ussd'] as String?,
  );

  /// orange_money ou moov_money.
  final String code;
  final bool enabled;

  /// Numéro marchand au format international (+226…).
  final String number;
  final String? holder;

  /// Modèle du code à composer : {numero} (8 chiffres) et {montant} sont remplacés, ex. *144*2*1*{numero}*{montant}#.
  final String? ussd;

  /// Numéro sans indicatif ni espaces (67402044).
  String get localDigits => localNumber.replaceAll(' ', '');

  /// Code prêt à composer pour [amountFcfa].
  String? dialCode(int amountFcfa) {
    final t = ussd?.trim();
    if (t == null || t.isEmpty) return null;
    return t.replaceAll('{numero}', localDigits).replaceAll('{montant}', '$amountFcfa');
  }

  String get label => code == 'orange_money' ? 'Orange Money' : 'Moov Money';

  /// « 67 40 20 44 » (sans l'indicatif du pays).
  String get localNumber {
    final digits = number.replaceAll(RegExp(r'[^0-9]'), '');
    final local = digits.startsWith('226') && digits.length == 11 ? digits.substring(3) : digits;
    return [for (var i = 0; i < local.length; i += 2) local.substring(i, min(i + 2, local.length))].join(' ');
  }

  Map<String, dynamic> toJson() => {'enabled': enabled, 'number': number, 'holder': holder, 'ussd': ussd};
}

/// Capture envoyée pour une commande.
class PaymentProof {
  const PaymentProof({
    required this.id,
    required this.method,
    required this.amountFcfa,
    required this.status,
    required this.createdAt,
    this.rejectReason,
    this.imagePath,
  });

  factory PaymentProof.fromJson(Map<String, dynamic> j) => PaymentProof(
    id: j['id'] as String,
    method: j['method'] as String,
    amountFcfa: (j['amount_fcfa'] as num).toInt(),
    status: j['status'] as String,
    createdAt: DateTime.parse(j['created_at'] as String),
    rejectReason: j['reject_reason'] as String?,
    imagePath: j['image_path'] as String?,
  );

  final String id;
  final String method;
  final int amountFcfa;

  /// pending, validated, rejected.
  final String status;
  final DateTime createdAt;
  final String? rejectReason;
  final String? imagePath;
}

/// Capture en attente de vérification (console).
class PendingProof {
  const PendingProof({
    required this.id,
    required this.orderId,
    required this.number,
    required this.method,
    required this.amountFcfa,
    required this.customer,
    required this.balanceFcfa,
    required this.createdAt,
    this.imagePath,
    this.status = 'pending',
    this.rejectReason,
    this.reviewedAt,
    this.reviewedBy,
    this.receiptNumber,
    this.validatedFcfa,
    this.customerId,
    this.groupWide = false,
    this.parts = const [],
  });

  factory PendingProof.fromJson(Map<String, dynamic> j) => PendingProof(
    status: j['status'] as String? ?? 'pending',
    rejectReason: j['reject_reason'] as String?,
    reviewedAt: DateTime.tryParse(j['reviewed_at'] as String? ?? ''),
    reviewedBy: j['reviewed_by'] as String?,
    receiptNumber: j['receipt_number'] as String?,
    validatedFcfa: (j['validated_fcfa'] as num?)?.toInt(),
    customerId: j['customer_id'] as String?,
    id: j['id'] as String,
    orderId: j['order_id'] as String,
    number: j['number'] as String,
    method: j['method'] as String,
    amountFcfa: (j['amount_fcfa'] as num).toInt(),
    customer: j['customer'] as String? ?? '—',
    balanceFcfa: (j['balance_fcfa'] as num? ?? 0).toInt(),
    createdAt: DateTime.parse(j['created_at'] as String),
    imagePath: j['image_path'] as String?,
    groupWide: j['group_wide'] == true,
    parts: [
      for (final x in (j['parts'] as List? ?? const []).cast<Map<String, dynamic>>())
        (
          id: x['id'] as String,
          number: x['number'] as String,
          shop: x['shop'] as String? ?? '',
          dueFcfa: (x['due_fcfa'] as num? ?? 0).toInt(),
          awaitingPayment: x['awaiting_payment'] == true,
          intended: x['intended'] == true,
        ),
    ],
  );

  final String id;
  final String orderId;
  final String number;
  final String method;
  final int amountFcfa;
  final String customer;
  final int balanceFcfa;
  final DateTime createdAt;
  final String? imagePath;

  /// Historique des captures (correction du 19/12/2026) : pending, validated, rejected ; vérification et reçu.
  final String status;
  final String? rejectReason;
  final DateTime? reviewedAt;
  final String? reviewedBy;
  final String? receiptNumber;
  final int? validatedFcfa;
  final String? customerId;

  /// Capture pour plusieurs parties : l'équipe coche celles qu'elle paie (29/12/2026).
  final bool groupWide;
  final List<ProofPart> parts;

  bool get pending => status == 'pending';
}

/// Partie d'une commande proposée à la vérification d'une capture ; [intended] : voulue par le client.
typedef ProofPart = ({String id, String number, String shop, int dueFcfa, bool awaitingPayment, bool intended});

/// Toutes les captures d'un filtre, avec les nombres par état.
typedef ProofList = ({List<PendingProof> items, Map<String, int> counts});

class MobileMoneyRepository {
  MobileMoneyRepository(this._client);

  final SupabaseClient _client;
  static const bucket = 'payment-proofs';

  Future<T> _guard<T>(Future<T> Function() op) async {
    try {
      return await op();
    } catch (e) {
      throw mapCatalogError(e);
    }
  }

  Future<List<MobileMoneyMethod>> methods() => _guard(() async {
    final r = await _client.from('app_settings').select('value').eq('key', 'payments.mobile_money').maybeSingle();
    final v = r?['value'];
    if (v is! Map) return const <MobileMoneyMethod>[];
    return [
      for (final code in const ['orange_money', 'moov_money'])
        if (v[code] is Map) MobileMoneyMethod.fromJson(code, Map<String, dynamic>.from(v[code] as Map)),
    ];
  });

  Future<List<PaymentProof>> proofs(String orderId) => _guard(() async {
    final rows = await _client
        .from('payment_proofs')
        .select('id, method, amount_fcfa, status, created_at, reject_reason, image_path')
        .eq('order_id', orderId)
        .order('created_at', ascending: false);
    return [for (final r in rows) PaymentProof.fromJson(r)];
  });

  /// Dépose la capture puis la déclare ; la capture est retirée si la déclaration échoue.
  Future<void> submit({
    required String orderId,
    required String method,
    required int amountFcfa,
    required Uint8List bytes,
    required String extension,
    bool wholeOrder = false,
    List<String>? partIds,
  }) => _guard(() async {
    final ext = const {'png', 'webp'}.contains(extension.toLowerCase()) ? extension.toLowerCase() : 'jpg';
    final id = List.generate(16, (_) => Random.secure().nextInt(16).toRadixString(16)).join();
    final path = '$orderId/$id.$ext';
    await _client.storage
        .from(bucket)
        .uploadBinary(path, bytes, fileOptions: FileOptions(contentType: ext == 'jpg' ? 'image/jpeg' : 'image/$ext'));
    try {
      await _client.rpc<dynamic>(
        'submit_payment_proof',
        params: {
          'p_order_id': orderId,
          'p_method': method,
          'p_amount_fcfa': amountFcfa,
          'p_image_path': path,
          if (wholeOrder) 'p_group': true,
          // Capture commune : les parties que le client paie ; l'équipe choisit en vérifiant.
          if (wholeOrder && partIds != null) 'p_parts': partIds,
        },
      );
    } catch (_) {
      await _client.storage.from(bucket).remove([path]).catchError((_) => <FileObject>[]);
      rethrow;
    }
  });

  /// Lien temporaire (10 min) vers une capture.
  Future<String> signedUrl(String path) => _guard(() async => _client.storage.from(bucket).createSignedUrl(path, 600));

  Future<List<PendingProof>> pending() => _guard(() async {
    final rows = await _client.rpc<List<dynamic>>('pending_payment_proofs');
    return [for (final r in rows.cast<Map<String, dynamic>>()) PendingProof.fromJson(r)];
  });

  /// Toutes les captures (null), ou celles d'un état : pending, validated, rejected (`admin_payment_proofs`).
  Future<ProofList> list({String? status}) => _guard(() async {
    final j = await _client.rpc<Map<String, dynamic>>(
      'admin_payment_proofs',
      params: {'p_status': status, 'p_limit': 200},
    );
    return (
      items: [for (final r in (j['items'] as List).cast<Map<String, dynamic>>()) PendingProof.fromJson(r)],
      counts: {for (final e in (j['counts'] as Map).entries) e.key as String: (e.value as num).toInt()},
    );
  });

  Future<String?> review(String id, {required bool accept, int? amountFcfa, String? reason, List<String>? parts}) =>
      _guard(() async {
        final r = await _client.rpc<Map<String, dynamic>>(
          'review_payment_proof',
          params: {
            'p_id': id,
            'p_accept': accept,
            'p_amount_fcfa': amountFcfa,
            'p_reason': reason,
            // Capture commune : les parties cochées par l'équipe.
            'p_parts': ?parts,
          },
        );
        return r['receipt_number'] as String?;
      });

  /// Enregistre Orange Money et Moov Money et, si donné, l'envoi des captures (une seule opération serveur).
  Future<void> saveMethods(List<MobileMoneyMethod> methods, {bool? proofsEnabled}) => _guard(
    () async => _client.rpc<dynamic>(
      'admin_update_settings',
      params: {
        'p_values': {
          'payments.mobile_money': {for (final m in methods) m.code: m.toJson()},
          'payments.proofs_enabled': ?proofsEnabled,
        },
      },
    ),
  );
}

final mobileMoneyRepositoryProvider = Provider<MobileMoneyRepository>(
  (ref) => MobileMoneyRepository(ref.watch(supabaseClientProvider)),
);

final mobileMoneyMethodsProvider = FutureProvider.autoDispose<List<MobileMoneyMethod>>((ref) async {
  try {
    return await ref.watch(mobileMoneyRepositoryProvider).methods();
  } catch (_) {
    return const <MobileMoneyMethod>[];
  }
});

final paymentProofsProvider = FutureProvider.autoDispose.family<List<PaymentProof>, String>(
  (ref, orderId) => ref.watch(mobileMoneyRepositoryProvider).proofs(orderId),
);

/// Captures de la console par état (null : toutes).
final proofListProvider = FutureProvider.autoDispose.family<ProofList, String?>(
  (ref, status) => ref.watch(mobileMoneyRepositoryProvider).list(status: status),
);

final pendingProofsProvider = FutureProvider.autoDispose<List<PendingProof>>(
  (ref) => ref.watch(mobileMoneyRepositoryProvider).pending(),
);
