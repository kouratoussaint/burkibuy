import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/supabase/providers.dart';
import '../../catalog/data/catalog_repository.dart';

/// Note de l'équipe sur un client (P2-A, C14, D99) : jamais visible du client.
class CustomerNote {
  const CustomerNote({
    required this.id,
    required this.body,
    required this.createdAt,
    required this.author,
    required this.canEdit,
    this.role,
  });

  factory CustomerNote.fromJson(Map<String, dynamic> j) => CustomerNote(
    id: j['id'] as String,
    body: j['body'] as String,
    createdAt: DateTime.parse(j['created_at'] as String),
    author: j['author'] as String? ?? 'Équipe',
    role: j['role'] as String?,
    canEdit: j['can_edit'] as bool? ?? false,
  );

  final String id;
  final String body;
  final DateTime createdAt;
  final String author;
  final String? role;

  /// Auteur de la note, ou rôle qui gère l'équipe.
  final bool canEdit;
}

typedef CustomerNotes = ({List<CustomerNote> items, bool canAdd});

class CustomerNotesRepository {
  CustomerNotesRepository(this._client);

  final SupabaseClient _client;

  Future<T> _guard<T>(Future<T> Function() op) async {
    try {
      return await op();
    } on PostgrestException catch (e) {
      if (const {'22023', 'P0002', '42501'}.contains(e.code)) throw CatalogFailure(e.message);
      throw mapCatalogError(e);
    } catch (e) {
      if (e is CatalogFailure) rethrow;
      throw mapCatalogError(e);
    }
  }

  Future<CustomerNotes> list(String userId) => _guard(() async {
    final j = await _client.rpc<Map<String, dynamic>>('admin_customer_notes', params: {'p_user_id': userId});
    return (
      items: [for (final n in (j['items'] as List? ?? const []).cast<Map<String, dynamic>>()) CustomerNote.fromJson(n)],
      canAdd: j['can_add'] as bool? ?? false,
    );
  });

  Future<void> save(String userId, String body, {String? id}) => _guard(
    () => _client.rpc<dynamic>(
      'admin_customer_note_save',
      params: {'p_user_id': userId, 'p_body': body.trim(), 'p_id': id},
    ),
  );

  Future<void> delete(String id) =>
      _guard(() => _client.rpc<dynamic>('admin_customer_note_delete', params: {'p_id': id}));
}

final customerNotesRepositoryProvider = Provider<CustomerNotesRepository>(
  (ref) => CustomerNotesRepository(ref.watch(supabaseClientProvider)),
);

final customerNotesProvider = FutureProvider.autoDispose.family<CustomerNotes, String>(
  (ref, userId) => ref.watch(customerNotesRepositoryProvider).list(userId),
);
