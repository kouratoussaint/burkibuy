import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/config/env.dart';

/// Erreur d'authentification présentée à l'utilisateur, en français clair.
class AuthFailure implements Exception {
  const AuthFailure(this.userMessage, {this.emailNotConfirmed = false, this.detail});

  /// Message des maquettes (planche 11).
  final String userMessage;
  final bool emailNotConfirmed;

  /// Détail technique, affiché seulement dans l'APK de test (Env.showErrorDetails).
  final String? detail;

  String get message =>
      Env.showErrorDetails && detail != null ? '$userMessage\n[$detail ; ${Env.diagnostic}]' : userMessage;

  @override
  String toString() => message;
}

/// Accès à Supabase Auth. Toute règle de sécurité reste appliquée côté serveur.
class AuthRepository {
  AuthRepository(this._auth);

  final GoTrueClient _auth;

  Session? get currentSession => _auth.currentSession;
  Stream<AuthState> get changes => _auth.onAuthStateChange;

  Future<void> signUp({required String email, required String password}) => _guard(() async {
    await _auth.signUp(
      email: email.trim(),
      password: password,
      emailRedirectTo: Env.authRedirect,
      data: {'terms_version': Env.termsVersion},
    );
  });

  Future<void> signIn({required String email, required String password}) => _guard(() async {
    await _auth.signInWithPassword(email: email.trim(), password: password);
  });

  Future<void> resendVerification(String email) => _guard(() async {
    await _auth.resend(type: OtpType.signup, email: email.trim(), emailRedirectTo: Env.authRedirect);
  });

  Future<void> sendPasswordReset(String email) => _guard(() async {
    await _auth.resetPasswordForEmail(email.trim(), redirectTo: Env.authRedirect);
  });

  Future<void> updatePassword(String password) => _guard(() async {
    await _auth.updateUser(UserAttributes(password: password));
  });

  Future<void> signOut() => _guard(() => _auth.signOut());

  Future<void> _guard(Future<void> Function() action) async {
    try {
      await action();
    } on AuthException catch (e) {
      throw mapAuthError(e);
    } catch (e) {
      throw AuthFailure('Connexion impossible. Vérifiez votre réseau et réessayez.', detail: e.runtimeType.toString());
    }
  }
}

/// Traduit les erreurs Supabase Auth en messages des maquettes (planche 11).
AuthFailure mapAuthError(AuthException e) {
  final raw = 'code=${e.code ?? '-'} http=${e.statusCode ?? '-'} ${e.message}';
  final detail = raw.length > 160 ? raw.substring(0, 160) : raw;
  // Réseau absent ou serveur injoignable : pas de réponse HTTP, donc pas de code.
  if (e is AuthRetryableFetchException || (e.code == null && e.statusCode == null)) {
    return AuthFailure('Connexion impossible. Vérifiez votre réseau et réessayez.', detail: detail);
  }
  final code = e.code ?? '';
  switch (code) {
    case 'invalid_credentials':
      return const AuthFailure('E-mail ou mot de passe incorrect.');
    case 'email_not_confirmed':
      return const AuthFailure('Confirmez d\'abord votre adresse e-mail.', emailNotConfirmed: true);
    case 'user_already_exists':
    case 'email_exists':
      return const AuthFailure('Un compte existe déjà avec cette adresse e-mail.');
    case 'weak_password':
      return const AuthFailure('Le mot de passe ne respecte pas toutes les règles.');
    case 'otp_expired':
      return const AuthFailure('Le lien a expiré. Demandez un nouveau lien.');
    case 'over_email_send_rate_limit':
    case 'over_request_rate_limit':
      return const AuthFailure('Trop de tentatives. Patientez un instant avant de réessayer.');
    case 'same_password':
      return const AuthFailure('Choisissez un mot de passe différent de l\'ancien.');
    default:
      return AuthFailure('Une erreur est survenue. Réessayez.', detail: detail);
  }
}
