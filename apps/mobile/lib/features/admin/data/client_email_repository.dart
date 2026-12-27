import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/supabase/providers.dart';
import '../../catalog/data/catalog_repository.dart';

/// E-mails aux clients (D96, maquette EC-M-Console) : envoi, quota Brevo du jour, e-mails activés.
class ClientEmailSettings {
  const ClientEmailSettings({
    required this.enabled,
    required this.sender,
    required this.replyTo,
    required this.attachReceipt,
    this.buttonUrl,
    this.buttonLabel = 'Ouvrir l’application',
    required this.dailyLimit,
    required this.usage,
    required this.accountSmtp,
    required this.configured,
    required this.events,
    this.pending = 0,
    this.lastError,
  });

  factory ClientEmailSettings.fromJson(Map<String, dynamic> j) {
    int n(Map? m, String k) => (m?[k] as num?)?.toInt() ?? 0;
    final u = j['usage'] as Map?;
    return ClientEmailSettings(
      enabled: j['enabled'] as bool? ?? false,
      sender: j['sender'] as String?,
      replyTo: j['reply_to'] as String?,
      attachReceipt: j['attach_receipt'] as bool? ?? true,
      buttonUrl: j['button_url'] as String?,
      buttonLabel: j['button_label'] as String? ?? 'Ouvrir l’application',
      dailyLimit: n(j, 'daily_limit'),
      usage: (account: n(u, 'account'), orders: n(u, 'orders'), promotions: n(u, 'promotions'), team: n(u, 'team')),
      accountSmtp: j['account_smtp'] as bool? ?? false,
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
      pending: n(j, 'pending'),
      lastError: j['last_error'] as String?,
    );
  }

  final bool enabled;
  final String? sender;
  final String? replyTo;
  final bool attachReceipt;

  /// Bouton des e-mails (B73) : lien (null : celui de l'application) et texte.
  final String? buttonUrl;
  final String buttonLabel;
  final int dailyLimit;
  final ({int account, int orders, int promotions, int team}) usage;
  final bool accountSmtp;
  final bool configured;
  final List<({String code, String label, String group, bool enabled})> events;
  final int pending;
  final String? lastError;

  int get usedToday => usage.account + usage.orders + usage.promotions + usage.team;
}

/// Fiche client › E-mails : adresse, choix du client, e-mails envoyés.
class CustomerEmails {
  const CustomerEmails({
    required this.email,
    required this.source,
    required this.orders,
    required this.promotions,
    required this.canEdit,
    required this.items,
  });

  factory CustomerEmails.fromJson(Map<String, dynamic> j) => CustomerEmails(
    email: j['email'] as String?,
    source: j['source'] as String?,
    orders: j['orders'] as bool? ?? true,
    promotions: j['promotions'] as bool? ?? false,
    canEdit: j['can_edit'] as bool? ?? false,
    items: [
      for (final i in (j['items'] as List? ?? const []).cast<Map<String, dynamic>>())
        (
          at: DateTime.parse((i['sent_at'] ?? i['created_at']) as String),
          subject: (i['subject'] ?? i['label'] ?? '') as String,
          status: i['status'] as String,
          reason: i['reason'] as String?,
        ),
    ],
  );

  final String? email;
  final String? source;
  final bool orders;
  final bool promotions;
  final bool canEdit;
  final List<({DateTime at, String subject, String status, String? reason})> items;
}

/// État d'un e-mail pour la fiche client.
String emailStatusLabel(String status, String? reason) => switch (status) {
  'sent' => 'Envoyé',
  'pending' => 'En attente',
  'skipped' => 'Non envoyé : ${(reason ?? '').toLowerCase()}',
  _ => 'Échec',
};

class ClientEmailRepository {
  ClientEmailRepository(this._client);

  final SupabaseClient _client;

  Future<T> _guard<T>(Future<T> Function() op) async {
    try {
      return await op();
    } on PostgrestException catch (e) {
      if (const {'22023', 'P0002'}.contains(e.code)) throw CatalogFailure(e.message);
      throw mapCatalogError(e);
    }
  }

  Future<ClientEmailSettings> get() => _guard(
    () async => ClientEmailSettings.fromJson(await _client.rpc<Map<String, dynamic>>('client_email_settings')),
  );

  Future<void> save({
    required bool enabled,
    required String replyTo,
    required bool attachReceipt,
    String? buttonUrl,
    String? buttonLabel,
    required int dailyLimit,
    required Map<String, bool> events,
  }) => _guard(
    () => _client.rpc<dynamic>(
      'client_email_save',
      params: {
        'p_config': {
          'enabled': enabled,
          'reply_to': replyTo.trim().isEmpty ? null : replyTo.trim(),
          'attach_receipt': attachReceipt,
          'button_url': ?buttonUrl?.trim(),
          'button_label': ?buttonLabel?.trim(),
          'daily_limit': dailyLimit,
          'events': events,
        },
      },
    ),
  );

  Future<CustomerEmails> customer(String userId) => _guard(
    () async => CustomerEmails.fromJson(
      await _client.rpc<Map<String, dynamic>>('admin_customer_emails', params: {'p_user_id': userId}),
    ),
  );

  Future<void> setCustomerEmail(String userId, String email) => _guard(
    () => _client.rpc<dynamic>(
      'admin_set_customer_email',
      params: {'p_user_id': userId, 'p_email': email.trim().isEmpty ? null : email.trim()},
    ),
  );
}

final clientEmailRepositoryProvider = Provider<ClientEmailRepository>(
  (ref) => ClientEmailRepository(ref.watch(supabaseClientProvider)),
);
final clientEmailProvider = FutureProvider.autoDispose<ClientEmailSettings>(
  (ref) => ref.watch(clientEmailRepositoryProvider).get(),
);
final customerEmailsProvider = FutureProvider.autoDispose.family<CustomerEmails, String>(
  (ref, id) => ref.watch(clientEmailRepositoryProvider).customer(id),
);
