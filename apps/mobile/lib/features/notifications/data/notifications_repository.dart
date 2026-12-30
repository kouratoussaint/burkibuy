import 'package:supabase_flutter/supabase_flutter.dart';

import '../../catalog/data/catalog_repository.dart';

/// Notification in-app (lot 6.6). Le texte est rédigé par le serveur à partir d'un modèle.
class AppNotification {
  const AppNotification({
    required this.id,
    required this.title,
    required this.body,
    required this.category,
    required this.createdAt,
    this.templateCode,
    this.route,
    this.readAt,
  });

  factory AppNotification.fromJson(Map<String, dynamic> j) => AppNotification(
    id: j['id'] as String,
    title: j['title'] as String,
    body: j['body'] as String,
    category: j['category'] as String,
    templateCode: j['template_code'] as String?,
    route: (j['data'] as Map?)?['route'] as String?,
    createdAt: DateTime.parse(j['created_at'] as String),
    readAt: j['read_at'] == null ? null : DateTime.parse(j['read_at'] as String),
  );

  final String id;
  final String title;
  final String body;

  /// `orders` ou `system` (onglets Commandes / Système).
  final String category;
  final String? templateCode;

  /// Lien profond vers l'écran concerné (ex. `/commandes/<id>`).
  final String? route;
  final DateTime createdAt;
  final DateTime? readAt;

  bool get unread => readAt == null;

  /// Retrait, règlement, somme due, paiement ou relevé (filtre « Argent »).
  bool get isMoney =>
      RegExp(r'payout|settlement|debt|payment|statement|refund|return_cash').hasMatch(templateCode ?? '');
}

/// Modèle de message modifiable par l'équipe (notifications.manage).
class NotificationTemplate {
  const NotificationTemplate({
    required this.code,
    required this.category,
    required this.audience,
    required this.title,
    required this.body,
    required this.pushBody,
    required this.active,
    required this.description,
  });

  factory NotificationTemplate.fromJson(Map<String, dynamic> j) => NotificationTemplate(
    code: j['code'] as String,
    category: j['category'] as String,
    audience: j['audience'] as String,
    title: j['title_tpl'] as String,
    body: j['body_tpl'] as String,
    pushBody: j['push_body_tpl'] as String,
    active: j['active'] as bool,
    description: j['description'] as String,
  );

  final String code;
  final String category;
  final String audience;
  final String title;
  final String body;
  final String pushBody;
  final bool active;
  final String description;
}

/// Canaux en plus de l'in-app (M10). Chacun attend son fournisseur pour être réellement envoyé.
const notificationChannels = <String, String>{
  'push': 'Notifications push',
  'whatsapp': 'WhatsApp',
  'sms': 'SMS',
  'email': 'E-mail',
};

class NotificationsRepository {
  NotificationsRepository(this._client);

  final SupabaseClient _client;

  Future<T> _guard<T>(Future<T> Function() op) async {
    try {
      return await op();
    } catch (e) {
      throw mapCatalogError(e);
    }
  }

  /// Notifications de l'utilisateur, mises à jour en direct (Realtime).
  Stream<List<AppNotification>> watch() {
    final uid = _client.auth.currentUser?.id;
    if (uid == null) return Stream.value(const <AppNotification>[]);
    return _client
        .from('notifications')
        .stream(primaryKey: ['id'])
        .eq('user_id', uid)
        .order('created_at')
        .limit(200)
        .map((rows) => [for (final r in rows) AppNotification.fromJson(r)]);
  }

  /// Marque comme lues les notifications données, ou toutes.
  Future<void> markRead([List<String>? ids]) =>
      _guard(() async => _client.rpc<dynamic>('mark_notifications_read', params: {'p_ids': ids}));

  Future<List<NotificationTemplate>> templates() => _guard(() async {
    final rows = await _client
        .from('notification_templates')
        .select()
        .order('audience', ascending: true)
        .order('code', ascending: true);
    return [for (final r in rows) NotificationTemplate.fromJson(r)];
  });

  Future<void> updateTemplate(
    String code, {
    required String title,
    required String body,
    required String pushBody,
    required bool active,
  }) => _guard(
    () async => _client
        .from('notification_templates')
        .update({'title_tpl': title, 'body_tpl': body, 'push_body_tpl': pushBody, 'active': active})
        .eq('code', code),
  );

  Future<Map<String, bool>> channels() => _guard(() async {
    final r = await _client.rpc<dynamic>('get_notification_channels');
    return {for (final c in notificationChannels.keys) c: (r is Map ? r[c] : null) == true};
  });

  Future<void> setChannels(Map<String, bool> channels) =>
      _guard(() async => _client.rpc<dynamic>('set_notification_channels', params: {'p_channels': channels}));

  /// Numéro WhatsApp de l'atelier (M11), paramètre public.
  Future<String?> supportWhatsapp() => _guard(() async {
    final r = await _client.from('app_settings').select('value').eq('key', 'support.whatsapp_e164').maybeSingle();
    final v = r?['value'];
    return v is String && v.isNotEmpty ? v : null;
  });

  /// Préférences de l'utilisateur (catégories, push, WhatsApp).
  Future<NotificationPreferences> preferences() => _guard(
    () async => NotificationPreferences.fromJson(
      Map<String, dynamic>.from(await _client.rpc<Map<String, dynamic>>('get_my_notification_preferences')),
    ),
  );

  /// Invité (sans compte) : adresse facultative pour le suivi par e-mail, et accord pour les promotions (D96).
  Future<void> setContactEmail(String? email, {bool promotions = false}) => _guard(
    () async => _client.rpc<dynamic>(
      'set_my_contact_email',
      params: {'p_email': (email ?? '').trim().isEmpty ? null : email!.trim(), 'p_promotions': promotions},
    ),
  );

  Future<NotificationPreferences> setPreferences(Map<String, bool> changes) => _guard(
    () async => NotificationPreferences.fromJson(
      Map<String, dynamic>.from(
        await _client.rpc<Map<String, dynamic>>('set_my_notification_preferences', params: {'p_prefs': changes}),
      ),
    ),
  );
}

/// Préférences de notification (lot 10.2).
class NotificationPreferences {
  const NotificationPreferences({
    this.orders = true,
    this.promotions = true,
    this.account = true,
    this.push = true,
    this.whatsapp = false,
    this.emailOrders = true,
    this.emailPromotions = false,
    this.email,
    this.emailSource,
    this.payments = true,
    this.favorites = true,
    this.reopen = true,
    this.points = true,
  });

  factory NotificationPreferences.fromJson(Map<String, dynamic> j) => NotificationPreferences(
    orders: j['orders'] as bool? ?? true,
    promotions: j['promotions'] as bool? ?? true,
    account: j['account'] as bool? ?? true,
    push: j['push'] as bool? ?? true,
    whatsapp: j['whatsapp'] as bool? ?? false,
    emailOrders: j['email_orders'] as bool? ?? true,
    emailPromotions: j['email_promotions'] as bool? ?? false,
    email: j['email'] as String?,
    emailSource: j['email_source'] as String?,
    payments: j['payments'] as bool? ?? true,
    favorites: j['favorites'] as bool? ?? true,
    reopen: j['reopen'] as bool? ?? true,
    points: j['points'] as bool? ?? true,
  );

  final bool orders;
  final bool promotions;
  final bool account;
  final bool push;
  final bool whatsapp;

  /// E-mails aux clients (D96) : commandes activées par défaut, promotions coupées (le client les active).
  final bool emailOrders;
  final bool emailPromotions;

  /// Adresse d'envoi : celle du compte (« compte ») ou l'adresse facultative (« fiche ») ; null : pas d'e-mail.
  final String? email;
  final String? emailSource;

  /// Choix fins (lot 5) : paiements et rappels, favoris, réouverture d'une boutique, points.
  final bool payments;
  final bool favorites;
  final bool reopen;
  final bool points;

  Map<String, dynamic> toJson() => {
    'orders': orders,
    'promotions': promotions,
    'account': account,
    'push': push,
    'whatsapp': whatsapp,
    'email_orders': emailOrders,
    'email_promotions': emailPromotions,
    'email': email,
    'email_source': emailSource,
    'payments': payments,
    'favorites': favorites,
    'reopen': reopen,
    'points': points,
  };

  bool operator [](String key) => switch (key) {
    'orders' => orders,
    'promotions' => promotions,
    'account' => account,
    'push' => push,
    'email_orders' => emailOrders,
    'email_promotions' => emailPromotions,
    'payments' => payments,
    'favorites' => favorites,
    'reopen' => reopen,
    'points' => points,
    _ => whatsapp,
  };
}
