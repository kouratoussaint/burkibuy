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

/// Une information insérable dans un modèle : {{famille.champ}} (ME2).
typedef EmailTag = ({String tag, String family, String label});

/// Familles de balises, dans l'ordre du menu « Insérer une information ».
const emailTagFamilies = {
  'client': 'Client',
  'commande': 'Commande',
  'paiement': 'Paiement',
  'fidelite': 'Fidélité',
  'article': 'Article',
  'annonce': 'Annonce',
  'reponse': 'Réponse',
  'avis': 'Avis',
  'retour': 'Retour',
  'stock': 'Stock',
  'caisse': 'Caisse',
  'promo': 'Code promo',
  'boutique': 'Boutique',
  'action': 'Action',
};

/// Modèle d'e-mail à l'administrateur (ME2) : objet et texte avec balises, bouton « Ouvrir dans la console ».
class EmailTemplate {
  const EmailTemplate({
    required this.event,
    required this.label,
    required this.group,
    required this.subject,
    required this.body,
    required this.showButton,
    required this.modified,
    required this.tags,
    this.enabled = true,
  });

  factory EmailTemplate.fromJson(Map<String, dynamic> j) => EmailTemplate(
    enabled: j['enabled'] as bool? ?? true,
    event: j['event'] as String,
    label: j['label'] as String,
    group: j['group'] as String,
    subject: j['subject'] as String,
    body: j['body'] as String,
    showButton: j['show_button'] as bool? ?? true,
    modified: j['modified'] as bool? ?? false,
    tags: [
      for (final t in (j['tags'] as List? ?? const []).cast<Map<String, dynamic>>())
        (tag: t['tag'] as String, family: t['family'] as String, label: t['label'] as String),
    ],
  );

  final String event;
  final String label;
  final String group;
  final String subject;
  final String body;
  final bool showButton;
  final bool modified;
  final List<EmailTag> tags;

  /// E-mails aux clients (D96) : envoi activé pour ce modèle.
  final bool enabled;
}

class EmailTemplates {
  const EmailTemplates({required this.footer, required this.templates});

  factory EmailTemplates.fromJson(Map<String, dynamic> j) => EmailTemplates(
    footer: j['footer'] as String? ?? '',
    templates: [
      for (final t in (j['templates'] as List? ?? const []).cast<Map<String, dynamic>>()) EmailTemplate.fromJson(t),
    ],
  );

  final String footer;
  final List<EmailTemplate> templates;
}

typedef EmailArticle = ({String article, String? variante, int quantite, String prix});

/// Aperçu rendu par le serveur avec la dernière commande (ou un exemple).
class EmailPreview {
  const EmailPreview({
    required this.subject,
    required this.body,
    required this.footer,
    required this.articles,
    required this.values,
    this.notice,
    this.unsubscribe = false,
    this.button,
  });

  factory EmailPreview.fromJson(Map<String, dynamic> j) => EmailPreview(
    notice: j['notice'] as String?,
    unsubscribe: j['unsubscribe'] as bool? ?? false,
    button: j['button'] as String?,
    subject: j['subject'] as String? ?? '',
    body: j['body'] as String? ?? '',
    footer: j['footer'] as String? ?? '',
    articles: [
      for (final a in (j['articles'] as List? ?? const []).cast<Map<String, dynamic>>())
        (
          article: a['article'] as String,
          variante: a['variante'] as String?,
          quantite: (a['quantite'] as num).toInt(),
          prix: a['prix'] as String,
        ),
    ],
    values: {for (final e in ((j['values'] as Map?) ?? const {}).entries) e.key.toString(): e.value.toString()},
  );

  final String subject;
  final String body;
  final String footer;
  final List<EmailArticle> articles;
  final Map<String, String> values;

  /// E-mails aux clients : mention automatique et lien « Ne plus recevoir ces e-mails » (promotions).
  final String? notice;
  final bool unsubscribe;

  /// Texte du bouton réglé (e-mails aux clients, B73).
  final String? button;
}

/// Texte sans les marques de valeur (U+E000 … U+E001) posées par le serveur autour des informations insérées.
String unmarkEmail(String s) => s.replaceAll(RegExp('[\uE000\uE001]'), '');

/// Modèles de l'équipe (ME2) ou des clients (D96) : mêmes fonctions serveur, préfixe différent.
enum EmailKind {
  admin(
    'admin_email',
    'Ouvrir dans la console',
    'Pied de page commun',
    '/admin/emails/modeles',
    'Une information inconnue ou sans rapport avec cette action est refusée à l’enregistrement. Information vide : « — ».',
  ),
  client(
    'client_email',
    'Ouvrir l’application',
    'Pied de page des e-mails clients',
    '/admin/emails-clients/modeles',
    'Le test part aux adresses de l’équipe, jamais à un client. Information absente : « — ».',
  );

  const EmailKind(this.prefix, this.button, this.footerTitle, this.route, this.hint);
  final String prefix;
  final String button;
  final String footerTitle;
  final String route;
  final String hint;

  String pathFor(String event) => '$route/${Uri.encodeComponent(event)}';
  Provider<EmailTemplateRepository> get repository =>
      this == admin ? emailTemplateRepositoryProvider : clientEmailTemplateRepositoryProvider;
  FutureProvider<EmailTemplates> get templates => this == admin ? emailTemplatesProvider : clientEmailTemplatesProvider;
}

class EmailTemplateRepository {
  EmailTemplateRepository(this._client, {this.prefix = 'admin_email'});

  final SupabaseClient _client;
  final String prefix;

  Future<T> _guard<T>(Future<T> Function() op) async {
    try {
      return await op();
    } on PostgrestException catch (e) {
      if (const {'22023', 'P0002'}.contains(e.code)) throw CatalogFailure(e.message);
      throw mapCatalogError(e);
    }
  }

  Future<EmailTemplates> list() =>
      _guard(() async => EmailTemplates.fromJson(await _client.rpc<Map<String, dynamic>>('${prefix}_templates_list')));

  Future<EmailPreview> preview(String event, String subject, String body) => _guard(
    () async => EmailPreview.fromJson(
      await _client.rpc<Map<String, dynamic>>(
        '${prefix}_preview',
        params: {'p_event': event, 'p_subject': subject, 'p_body': body, 'p_footer': null},
      ),
    ),
  );

  Future<void> save(String event, String subject, String body, bool showButton) => _guard(
    () => _client.rpc<dynamic>(
      '${prefix}_template_save',
      params: {'p_event': event, 'p_subject': subject, 'p_body': body, 'p_show_button': showButton},
    ),
  );

  Future<void> reset(String event) =>
      _guard(() => _client.rpc<dynamic>('${prefix}_template_reset', params: {'p_event': event}));

  Future<void> saveFooter(String footer) =>
      _guard(() => _client.rpc<dynamic>('${prefix}_footer_save', params: {'p_footer': footer}));

  Future<void> test(String event) =>
      _guard(() => _client.rpc<dynamic>('${prefix}_template_test', params: {'p_event': event}));

  /// E-mails aux clients : envoi activé ou coupé pour un modèle.
  Future<void> setEnabled(String event, bool enabled) =>
      _guard(() => _client.rpc<dynamic>('client_email_set_event', params: {'p_event': event, 'p_enabled': enabled}));
}

final emailTemplateRepositoryProvider = Provider<EmailTemplateRepository>(
  (ref) => EmailTemplateRepository(ref.watch(supabaseClientProvider)),
);
final emailTemplatesProvider = FutureProvider.autoDispose<EmailTemplates>(
  (ref) => ref.watch(emailTemplateRepositoryProvider).list(),
);
final clientEmailTemplateRepositoryProvider = Provider<EmailTemplateRepository>(
  (ref) => EmailTemplateRepository(ref.watch(supabaseClientProvider), prefix: 'client_email'),
);
final clientEmailTemplatesProvider = FutureProvider.autoDispose<EmailTemplates>(
  (ref) => ref.watch(clientEmailTemplateRepositoryProvider).list(),
);
