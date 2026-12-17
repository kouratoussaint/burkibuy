import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/supabase/providers.dart';
import '../../catalog/data/catalog_repository.dart';

/// E-mails à l'administrateur (Brevo) : adresses, expéditeur, actions cochées, état des envois.
class AdminEmailSettings {
  const AdminEmailSettings({
    required this.recipients,
    required this.sender,
    required this.configured,
    required this.events,
    this.sent7d = 0,
    this.pending = 0,
    this.failed7d = 0,
    this.lastError,
  });

  factory AdminEmailSettings.fromJson(Map<String, dynamic> j) => AdminEmailSettings(
    recipients: [for (final r in (j['recipients'] as List? ?? const [])) r.toString()],
    sender: j['sender'] as String?,
    configured: j['configured'] as bool? ?? false,
    events: [
      for (final e in (j['events'] as List? ?? const []).cast<Map<String, dynamic>>())
        (
          code: e['code'] as String,
          label: e['label'] as String,
          group: e['group'] as String,
          enabled: e['enabled'] as bool,
        ),
    ],
    sent7d: (j['sent_7d'] as num?)?.toInt() ?? 0,
    pending: (j['pending'] as num?)?.toInt() ?? 0,
    failed7d: (j['failed_7d'] as num?)?.toInt() ?? 0,
    lastError: j['last_error'] as String?,
  );

  final List<String> recipients;
  final String? sender;
  final bool configured;
  final List<({String code, String label, String group, bool enabled})> events;
  final int sent7d;
  final int pending;
  final int failed7d;
  final String? lastError;
}

/// Adresses saisies une par ligne (ou séparées par des virgules).
List<String> parseRecipients(String raw) =>
    raw.split(RegExp(r'[\n,;]')).map((s) => s.trim()).where((s) => s.isNotEmpty).toList();

class AdminEmailRepository {
  AdminEmailRepository(this._client);

  final SupabaseClient _client;

  Future<T> _guard<T>(Future<T> Function() op) async {
    try {
      return await op();
    } on PostgrestException catch (e) {
      if (const {'22023', 'P0002'}.contains(e.code)) throw CatalogFailure(e.message);
      throw mapCatalogError(e);
    }
  }

  Future<AdminEmailSettings> get() =>
      _guard(() async => AdminEmailSettings.fromJson(await _client.rpc<Map<String, dynamic>>('admin_email_settings')));

  Future<void> save({required List<String> recipients, required String sender, required Map<String, bool> events}) =>
      _guard(
        () => _client.rpc<dynamic>(
          'admin_email_save',
          params: {
            'p_config': {
              'recipients': recipients,
              'sender': sender.trim().isEmpty ? null : sender.trim(),
              'events': events,
            },
          },
        ),
      );

  Future<void> test() => _guard(() => _client.rpc<dynamic>('admin_email_test'));
}

final adminEmailRepositoryProvider = Provider<AdminEmailRepository>(
  (ref) => AdminEmailRepository(ref.watch(supabaseClientProvider)),
);
final adminEmailProvider = FutureProvider.autoDispose<AdminEmailSettings>(
  (ref) => ref.watch(adminEmailRepositoryProvider).get(),
);
