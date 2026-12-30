import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/supabase/providers.dart';
import '../catalog/data/catalog_repository.dart';

/// Lot C7 : journal des opérations (lecture seule, permission audit.read) ; phrases écrites par le serveur (lot 3).
class AuditItem {
  const AuditItem({
    required this.id,
    required this.at,
    required this.tone,
    required this.title,
    required this.detail,
    required this.entityLabel,
    this.actor,
    this.rows = const [],
  });

  factory AuditItem.fromJson(Map<String, dynamic> j) {
    final line = (j['line'] as Map).cast<String, dynamic>();
    return AuditItem(
      id: (j['id'] as num).toInt(),
      at: DateTime.parse(j['at'] as String).toLocal(),
      tone: line['tone'] as String,
      title: line['title'] as String,
      // « 4 800 F » ne se coupe pas en deux lignes.
      detail: (line['detail'] as String).replaceAllMapped(RegExp(r'(?<=\d) (?=\d{3}|F\b)'), (_) => '\u00a0'),
      entityLabel: j['entity_label'] as String,
      actor: j['actor'] as String?,
      rows: [
        for (final r in (line['rows'] as List? ?? const []).cast<Map<String, dynamic>>())
          (label: r['label'] as String, before: r['before'] as String?, after: r['after'] as String? ?? 'vide'),
      ],
    );
  }

  final int id;
  final DateTime at;

  /// create, update, delete, money ou access : la couleur et l'icône.
  final String tone;
  final String title;
  final String detail;
  final String entityLabel;
  final String? actor;
  final List<({String label, String? before, String after})> rows;
}

typedef AuditPage = ({List<AuditItem> items, int? nextBefore, List<({String entity, String label})> entities});

class AuditRepository {
  AuditRepository(this._client);

  final SupabaseClient _client;

  Future<AuditPage> page({String? entity, String? search, int? before}) async {
    try {
      final r = await _client.rpc<Map<String, dynamic>>(
        'admin_audit_log',
        params: {
          'p_entity': entity,
          'p_search': search == null || search.trim().isEmpty ? null : search.trim(),
          'p_before': before,
          'p_limit': 50,
        },
      );
      return (
        items: [for (final i in (r['items'] as List).cast<Map<String, dynamic>>()) AuditItem.fromJson(i)],
        nextBefore: (r['next_before'] as num?)?.toInt(),
        entities: [
          for (final e in (r['entities'] as List).cast<Map<String, dynamic>>())
            (entity: e['entity'] as String, label: e['label'] as String),
        ],
      );
    } on PostgrestException catch (e) {
      throw mapCatalogError(e);
    }
  }
}

final auditRepositoryProvider = Provider<AuditRepository>((ref) => AuditRepository(ref.watch(supabaseClientProvider)));
