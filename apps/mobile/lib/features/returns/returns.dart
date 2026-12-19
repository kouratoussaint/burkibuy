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
const returnStatuses = {
  'pending': 'En attente de réponse',
  'accepted': 'Acceptée',
  'rejected': 'Refusée',
  'closed': 'Clôturée',
};

class ReturnRequest {
  const ReturnRequest({
    required this.id,
    required this.orderId,
    required this.orderItemId,
    required this.reason,
    required this.wish,
    required this.status,
    required this.createdAt,
    this.description,
    this.staffNote,
    this.photoPath,
    this.orderNumber,
    this.customerId,
    this.customerName,
  });

  factory ReturnRequest.fromJson(Map<String, dynamic> j) => ReturnRequest(
    id: j['id'] as String,
    orderId: j['order_id'] as String,
    orderItemId: j['order_item_id'] as String,
    reason: j['reason'] as String,
    wish: j['wish'] as String,
    status: j['status'] as String,
    createdAt: DateTime.parse(j['created_at'] as String),
    description: j['description'] as String?,
    staffNote: j['staff_note'] as String?,
    photoPath: j['photo_path'] as String?,
    orderNumber: (j['orders'] as Map?)?['number'] as String?,
    customerId: j['customer_id'] as String?,
    customerName: j['customer_name'] as String?,
  );

  final String id;
  final String orderId;
  final String orderItemId;
  final String reason;
  final String wish;
  final String status;
  final DateTime createdAt;
  final String? description;
  final String? staffNote;
  final String? photoPath;
  final String? orderNumber;

  /// Renseignés par la liste de l'équipe (`admin_open_returns`, R1) ; absents côté client.
  final String? customerId;
  final String? customerName;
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

  Future<List<ReturnRequest>> forOrder(String orderId) => _guard(() async {
    final rows = await _client.from('return_requests').select().eq('order_id', orderId).order('created_at');
    return [for (final r in rows) ReturnRequest.fromJson(r)];
  });

  Future<void> create({
    required String orderId,
    required String orderItemId,
    required String reason,
    required String wish,
    String? description,
    Uint8List? photo,
    String photoExtension = 'jpg',
  }) => _guard(() async {
    String? path;
    if (photo != null) {
      final id = List.generate(16, (_) => Random.secure().nextInt(16).toRadixString(16)).join();
      path = '$orderId/$id.${photoExtension == 'png' ? 'png' : 'jpg'}';
      await _client.storage
          .from(bucket)
          .uploadBinary(
            path,
            photo,
            fileOptions: FileOptions(contentType: photoExtension == 'png' ? 'image/png' : 'image/jpeg'),
          );
    }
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

  Future<List<ReturnRequest>> open() => _guard(() async {
    final rows = await _client.rpc<List<dynamic>>('admin_open_returns');
    return [for (final r in rows.cast<Map<String, dynamic>>()) ReturnRequest.fromJson(r)];
  });

  Future<void> decide(String id, String status, {String? note}) => _guard(
    () async => _client.rpc<dynamic>('decide_return_request', params: {'p_id': id, 'p_status': status, 'p_note': note}),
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

final orderReturnsProvider = FutureProvider.autoDispose.family<List<ReturnRequest>, String>((ref, orderId) async {
  try {
    return await ref.watch(returnsRepositoryProvider).forOrder(orderId);
  } catch (_) {
    return const <ReturnRequest>[];
  }
});

final openReturnsProvider = FutureProvider.autoDispose<List<ReturnRequest>>(
  (ref) => ref.watch(returnsRepositoryProvider).open(),
);

final faqProvider = FutureProvider.autoDispose<List<FaqEntry>>((ref) => ref.watch(returnsRepositoryProvider).faq());
