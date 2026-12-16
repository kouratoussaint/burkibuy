import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Suivi des plantages (lot 10.9) : chaque erreur non gérée est envoyée au journal technique du serveur
/// (message et début de pile ; aucune donnée saisie). Dix envois au plus par lancement, sans doublon.
class ErrorReporter {
  ErrorReporter(this._send);

  final Future<void> Function(String message, String? stack, bool fatal) _send;
  final _seen = <String>{};

  static const maxPerLaunch = 10;

  Future<void> report(Object error, StackTrace? stack, {bool fatal = false}) async {
    final message = error.toString().split('\n').first;
    if (_seen.length >= maxPerLaunch || !_seen.add(message)) return;
    final lines = stack?.toString().split('\n').take(12).join('\n');
    try {
      await _send(message, lines, fatal);
    } catch (_) {
      // Hors connexion : l'erreur n'est pas gardée.
    }
  }

  /// Branche le rapporteur sur les erreurs de Flutter et de la plateforme (hors mode débogage).
  static void install(SupabaseClient client) {
    if (kDebugMode) return;
    final reporter = ErrorReporter(
      (message, stack, fatal) => client.rpc<dynamic>(
        'report_app_error',
        params: {'p_message': message, 'p_stack': stack, 'p_platform': defaultTargetPlatform.name, 'p_fatal': fatal},
      ),
    );
    final previous = FlutterError.onError;
    FlutterError.onError = (details) {
      previous?.call(details);
      unawaited(reporter.report(details.exception, details.stack));
    };
    PlatformDispatcher.instance.onError = (error, stack) {
      unawaited(reporter.report(error, stack, fatal: true));
      return true;
    };
  }
}
