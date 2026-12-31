import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Notifications du téléphone (Android) : autorisées ou non, réglage du téléphone, affichage application ouverte.
/// Ailleurs que sur Android : rien n'est bloqué et rien ne s'affiche.
abstract final class PhoneNotifications {
  static const channel = MethodChannel('burkibuy/notifications');
  static int _id = 0;

  static Future<T?> _call<T>(String method, [Object? args]) async {
    try {
      return await channel.invokeMethod<T>(method, args);
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  static Future<bool> allowed() async => await _call<bool>('allowed') ?? true;

  static Future<void> openSettings() => _call<void>('openSettings');

  /// Vraie notification en haut de l'écran ; faux si le téléphone ne peut pas la montrer.
  static Future<bool> show(String? title, String? body, String? route) async =>
      await _call<bool>('show', {'id': 5000 + _id++ % 50, 'title': title, 'body': body, 'route': route}) ?? false;

  /// Notification touchée : application ouverte, puis application relancée par la notification.
  static Future<void> onTap(void Function(String route) open) async {
    void go(Object? r) {
      if (r is String && r.startsWith('/')) open(r);
    }

    channel.setMethodCallHandler((c) async {
      if (c.method == 'open') go(c.arguments);
    });
    go(await _call<String>('initialRoute'));
  }
}

/// Vrai quand la personne connectée a refusé ou coupé les notifications sur ce téléphone. Vérifié seulement après la
/// demande d'autorisation, puis à chaque retour dans l'application.
class NotificationsBlocked extends Notifier<bool> {
  bool _asked = false;

  @override
  bool build() => false;

  /// Autorisation demandée à la personne connectée.
  Future<void> asked() {
    _asked = true;
    return refresh();
  }

  Future<void> refresh() async {
    if (!_asked) return;
    final allowed = await PhoneNotifications.allowed();
    if (ref.mounted) state = _asked && !allowed;
  }

  void signedOut() {
    _asked = false;
    state = false;
  }
}

final notificationsBlockedProvider = NotifierProvider<NotificationsBlocked, bool>(NotificationsBlocked.new);
