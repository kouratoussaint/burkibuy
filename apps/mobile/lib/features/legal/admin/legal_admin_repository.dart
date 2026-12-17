import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/supabase/providers.dart';
import '../../catalog/data/catalog_repository.dart';

/// Textes juridiques modifiables (P2-D, D104) : permission « Paramètres ».
typedef LegalListItem = ({
  String id,
  String title,
  String version,
  bool requiresAcceptance,
  DateTime? draftAt,
  String? draftBy,
  int versions,
});

typedef LegalVersionItem = ({
  String id,
  String version,
  bool minor,
  String? note,
  DateTime publishedAt,
  String? publishedBy,
});

class LegalDetail {
  const LegalDetail({
    required this.id,
    required this.title,
    required this.body,
    required this.version,
    required this.requiresAcceptance,
    required this.publishedAt,
    required this.versions,
    this.publishedBy,
    this.draft,
  });

  factory LegalDetail.fromJson(Map<String, dynamic> j) {
    final d = j['draft'] as Map<String, dynamic>?;
    return LegalDetail(
      id: j['id'] as String,
      title: j['title'] as String,
      body: j['body'] as String,
      version: j['version'] as String,
      requiresAcceptance: j['requires_acceptance'] as bool,
      publishedAt: DateTime.parse(j['published_at'] as String).toLocal(),
      publishedBy: j['published_by'] as String?,
      draft: d == null
          ? null
          : (
              title: d['title'] as String,
              body: d['body'] as String,
              at: DateTime.parse(d['updated_at'] as String).toLocal(),
              by: d['updated_by'] as String?,
            ),
      versions: [
        for (final v in (j['versions'] as List? ?? const []).cast<Map<String, dynamic>>())
          (
            id: v['id'] as String,
            version: v['version'] as String,
            minor: v['minor'] as bool,
            note: v['note'] as String?,
            publishedAt: DateTime.parse(v['published_at'] as String).toLocal(),
            publishedBy: v['published_by'] as String?,
          ),
      ],
    );
  }

  final String id;
  final String title;
  final String body;
  final String version;
  final bool requiresAcceptance;
  final DateTime publishedAt;
  final String? publishedBy;
  final ({String title, String body, DateTime at, String? by})? draft;
  final List<LegalVersionItem> versions;
}

class LegalAdminRepository {
  LegalAdminRepository(this._client);

  final SupabaseClient _client;

  Future<T> _guard<T>(Future<T> Function() op) async {
    try {
      return await op();
    } on PostgrestException catch (e) {
      if (const {'22023', '42501'}.contains(e.code)) throw CatalogFailure(e.message);
      throw mapCatalogError(e);
    } catch (e) {
      if (e is CatalogFailure) rethrow;
      throw mapCatalogError(e);
    }
  }

  Future<List<LegalListItem>> list() => _guard(() async {
    final rows = await _client.rpc<List<dynamic>>('admin_legal_list');
    return [
      for (final r in rows.cast<Map<String, dynamic>>())
        (
          id: r['id'] as String,
          title: r['title'] as String,
          version: r['version'] as String,
          requiresAcceptance: r['requires_acceptance'] as bool,
          draftAt: r['draft_at'] == null ? null : DateTime.parse(r['draft_at'] as String).toLocal(),
          draftBy: r['draft_by'] as String?,
          versions: (r['versions'] as num).toInt(),
        ),
    ];
  });

  Future<LegalDetail> get(String id) => _guard(
    () async => LegalDetail.fromJson(await _client.rpc<Map<String, dynamic>>('admin_legal_get', params: {'p_id': id})),
  );

  Future<({String title, String body, String version})> version(String versionId) => _guard(() async {
    final r = await _client.rpc<Map<String, dynamic>>('admin_legal_version', params: {'p_version_id': versionId});
    return (title: r['title'] as String, body: r['body'] as String, version: r['version'] as String);
  });

  Future<void> saveDraft(String id, String title, String body) => _guard(
    () => _client.rpc<dynamic>('admin_legal_save_draft', params: {'p_id': id, 'p_title': title, 'p_body': body}),
  );

  Future<void> discardDraft(String id) =>
      _guard(() => _client.rpc<dynamic>('admin_legal_discard_draft', params: {'p_id': id}));

  Future<({String version, bool acceptance})> publish(String id, {required bool minor, String? note}) =>
      _guard(() async {
        final r = await _client.rpc<Map<String, dynamic>>(
          'admin_legal_publish',
          params: {'p_id': id, 'p_minor': minor, 'p_note': (note ?? '').trim().isEmpty ? null : note!.trim()},
        );
        return (version: r['version'] as String, acceptance: r['acceptance'] as bool);
      });
}

final legalAdminRepositoryProvider = Provider<LegalAdminRepository>(
  (ref) => LegalAdminRepository(ref.watch(supabaseClientProvider)),
);
final legalAdminListProvider = FutureProvider.autoDispose<List<LegalListItem>>(
  (ref) => ref.watch(legalAdminRepositoryProvider).list(),
);
final legalAdminDetailProvider = FutureProvider.autoDispose.family<LegalDetail, String>(
  (ref, id) => ref.watch(legalAdminRepositoryProvider).get(id),
);
