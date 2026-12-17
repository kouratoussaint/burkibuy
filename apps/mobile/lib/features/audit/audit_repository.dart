import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/supabase/providers.dart';
import '../catalog/data/catalog_repository.dart';

/// Lot C7 : journal des opérations (lecture seule, permission audit.read).
class AuditItem {
  const AuditItem({
    required this.id,
    required this.at,
    required this.action,
    required this.entityLabel,
    this.actor,
    this.changes = const {},
    this.record = const {},
  });

  factory AuditItem.fromJson(Map<String, dynamic> j) => AuditItem(
    id: (j['id'] as num).toInt(),
    at: DateTime.parse(j['at'] as String).toLocal(),
    action: j['action'] as String,
    entityLabel: j['entity_label'] as String,
    actor: j['actor'] as String?,
    changes: {
      for (final e in ((j['changes'] as Map?) ?? const {}).entries)
        e.key as String: ((e.value as List)[0], (e.value as List)[1]),
    },
    record: Map<String, Object?>.from((j['record'] as Map?) ?? const {}),
  );

  final int id;
  final DateTime at;
  final String action;
  final String entityLabel;
  final String? actor;
  final Map<String, (Object?, Object?)> changes;
  final Map<String, Object?> record;

  String get actionLabel => auditActionLabels[action] ?? action;

  /// Résumé : champs changés, ou nom / numéro de l'élément créé ou supprimé.
  String get summary {
    if (action == 'update') return changes.isEmpty ? 'aucun champ visible' : changes.keys.join(', ');
    final name = record['name'] ?? record['number'] ?? record['code'] ?? record['receipt_number'] ?? record['key'];
    return name == null ? '' : auditValue(name);
  }
}

const auditActionLabels = {
  'insert': 'Création',
  'update': 'Modification',
  'delete': 'Suppression',
  'order.modified': 'Commande modifiée',
};

String auditValue(Object? v) {
  if (v == null) return '—';
  final s = v is String ? v : (v is num || v is bool ? '$v' : jsonEncode(v));
  return s.length > 80 ? '${s.substring(0, 77)}…' : s;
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
