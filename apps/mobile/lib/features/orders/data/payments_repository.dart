import 'package:supabase_flutter/supabase_flutter.dart';

import '../../catalog/data/catalog_repository.dart';
import 'orders_repository.dart';

/// Encaissement du journal de caisse (lot 8.3).
class JournalEntry {
  const JournalEntry({
    required this.payment,
    required this.orderId,
    required this.orderNumber,
    this.note,
    this.customerId,
    this.customerName,
  });

  factory JournalEntry.fromJson(Map<String, dynamic> j) => JournalEntry(
    payment: PaymentView.fromJson(j),
    orderId: j['order_id'] as String,
    orderNumber: j['order_number'] as String,
    note: j['note'] as String?,
    customerId: j['customer_id'] as String?,
    customerName: j['customer_name'] as String?,
  );

  final PaymentView payment;
  final String orderId;
  final String orderNumber;
  final String? note;

  /// Client de la commande (R1) : nom affiché par l'aperçu (D106).
  final String? customerId;
  final String? customerName;
}

typedef Journal = ({List<JournalEntry> items, int totalFcfa, Map<PaymentMethod, int> byMethod, bool canVoid});

/// Encaissements à la réception (lot 8.3) : RPC record_payment (idempotent), void_payment, admin_list_payments.
class PaymentsRepository {
  PaymentsRepository(this._client);

  final SupabaseClient _client;

  Future<T> _guard<T>(Future<T> Function() op) async {
    try {
      return await op();
    } on PostgrestException catch (e) {
      if (const {'22023', 'P0002'}.contains(e.code)) throw CatalogFailure(e.message);
      throw mapCatalogError(e);
    } catch (e) {
      if (e is CatalogFailure) rethrow;
      throw mapCatalogError(e);
    }
  }

  /// Renvoie le numéro de reçu.
  Future<String> record(
    String orderId, {
    required int amountFcfa,
    required PaymentMethod method,
    required String idempotencyKey,
    String? reference,
    String? note,
  }) => _guard(() async {
    final r = await _client.rpc<Map<String, dynamic>>(
      'record_payment',
      params: {
        'p_order_id': orderId,
        'p_amount_fcfa': amountFcfa,
        'p_method': method.code,
        'p_idempotency_key': idempotencyKey,
        'p_reference': reference,
        'p_note': note,
      },
    );
    return r['receipt_number'] as String;
  });

  /// Contenu d'un reçu (RPC get_receipt : le client de la commande ou l'équipe).
  Future<Map<String, dynamic>> receipt(String paymentId) =>
      _guard(() => _client.rpc<Map<String, dynamic>>('get_receipt', params: {'p_payment_id': paymentId}));

  Future<void> voidPayment(String id, String reason) =>
      _guard(() async => _client.rpc<dynamic>('void_payment', params: {'p_payment_id': id, 'p_reason': reason}));

  Future<Journal> journal(DateTime from, DateTime to) => _guard(() async {
    String d(DateTime x) => '${x.year}-${x.month.toString().padLeft(2, '0')}-${x.day.toString().padLeft(2, '0')}';
    final j = await _client.rpc<Map<String, dynamic>>(
      'admin_list_payments',
      params: {'p_from': d(from), 'p_to': d(to)},
    );
    return (
      items: [for (final i in (j['items'] as List? ?? const []).cast<Map<String, dynamic>>()) JournalEntry.fromJson(i)],
      totalFcfa: (j['total_fcfa'] as num? ?? 0).toInt(),
      byMethod: {
        for (final e in (j['by_method'] as Map? ?? const {}).entries)
          PaymentMethod.of(e.key as String): (e.value as num).toInt(),
      },
      canVoid: j['can_void'] as bool? ?? false,
    );
  });
}
