import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../supabase/providers.dart';
import 'firebase_options.dart';
import 'phone_notifications.dart';

/// Démarrage de Firebase en cours (lancé sans attendre, pour ne pas retarder l'ouverture de l'application).
Future<bool> firebaseReady = Future.value(false);

/// Démarre Firebase (notifications push). Sans réseau ou hors Android : l'application fonctionne sans push.
Future<bool> initFirebase() => firebaseReady = () async {
  const options = firebaseAndroidOptions;
  if (kIsWeb || defaultTargetPlatform != TargetPlatform.android || options == null) return false;
  try {
    if (Firebase.apps.isEmpty) await Firebase.initializeApp(options: options);
    return true;
  } catch (_) {
    return false;
  }
}();

/// Ouvre l'écran d'une notification touchée (lien `route` des données, ex. `/commandes/<id>`).
typedef PushRouteOpener = void Function(String route);

/// Notification reçue application ouverte : titre, texte et lien `route` (son + bandeau, D108).
typedef PushForeground = void Function(String? title, String? body, String? route);

/// Notifications push du téléphone : demande d'autorisation (Android 13+), enregistrement du jeton auprès du
/// serveur à la connexion, retrait à la déconnexion, ouverture de l'écran lié quand on touche une notification.
/// Sans Firebase (tests, échec de démarrage), ne fait rien.
class PushService {
  PushService(this._client, {this.onAsked, this.onSignedOut});

  final SupabaseClient _client;

  /// Autorisation demandée à la personne connectée ; plus personne de connecté.
  final VoidCallback? onAsked;
  final VoidCallback? onSignedOut;
  final _subs = <StreamSubscription<Object?>>[];
  String? _token;

  bool get _enabled => Firebase.apps.isNotEmpty;

  Future<void> start(PushRouteOpener open, {PushForeground? onForeground}) async {
    await firebaseReady;
    if (!_enabled) return;
    final messaging = FirebaseMessaging.instance;
    _subs
      ..add(_client.auth.onAuthStateChange.listen((s) => s.session == null ? _unregister() : _register()))
      // Jeton FCM classique : l'enregistrement par identifiant d'installation (register/onRegistered) est désactivé
      // par défaut sur Android ; l'envoi côté serveur (FCM HTTP v1) cible ce jeton.
      // ignore: deprecated_member_use
      ..add(messaging.onTokenRefresh.listen((t) => _register(token: t)))
      ..add(FirebaseMessaging.onMessageOpenedApp.listen((m) => _open(m, open)))
      // Application au premier plan : Android n'affiche pas la notification, l'application la signale elle-même.
      ..add(
        FirebaseMessaging.onMessage.listen((m) {
          final route = m.data['route'];
          onForeground?.call(m.notification?.title, m.notification?.body, route is String ? route : null);
        }),
      );
    final initial = await messaging.getInitialMessage();
    if (initial != null) _open(initial, open);
    if (_client.auth.currentSession != null) unawaited(_register());
  }

  void _open(RemoteMessage m, PushRouteOpener open) {
    final route = m.data['route'];
    if (route is String && route.startsWith('/')) open(route);
  }

  Future<void> _register({String? token}) async {
    if (_client.auth.currentSession == null) return;
    try {
      await FirebaseMessaging.instance.requestPermission();
      onAsked?.call();
      // ignore: deprecated_member_use
      final t = token ?? await FirebaseMessaging.instance.getToken();
      if (t == null) return;
      _token = t;
      await _client.rpc<dynamic>('register_device_token', params: {'p_token': t, 'p_platform': 'android'});
    } catch (_) {
      // Hors connexion : nouvel essai au prochain démarrage ou changement de session.
    }
  }

  Future<void> _unregister() async {
    onSignedOut?.call();
    final t = _token;
    _token = null;
    if (t == null) return;
    try {
      await _client.rpc<dynamic>('unregister_device_token', params: {'p_token': t});
    } catch (_) {}
  }

  /// Appelé avant la déconnexion : le téléphone ne reçoit plus les notifications du compte.
  Future<void> beforeSignOut() async {
    if (!_enabled) return;
    // ignore: deprecated_member_use
    final t = _token ?? await FirebaseMessaging.instance.getToken().catchError((_) => null);
    if (t == null) return;
    try {
      await _client.rpc<dynamic>('unregister_device_token', params: {'p_token': t});
    } catch (_) {}
  }

  void dispose() {
    for (final s in _subs) {
      s.cancel();
    }
  }
}

final pushServiceProvider = Provider<PushService>((ref) {
  final s = PushService(
    ref.watch(supabaseClientProvider),
    onAsked: () => ref.read(notificationsBlockedProvider.notifier).asked(),
    onSignedOut: () => ref.read(notificationsBlockedProvider.notifier).signedOut(),
  );
  ref.onDispose(s.dispose);
  return s;
});
