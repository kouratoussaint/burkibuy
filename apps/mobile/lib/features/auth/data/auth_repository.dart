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
///
/// Sans compte (16/12/2026) : l'application ouvre une session invitée (connexion anonyme). Créer un compte
/// depuis cette session garde le même identifiant (commandes conservées) : l'e-mail est relié, puis le mot de
/// passe est posé une fois l'e-mail confirmé. Se connecter à un compte existant reprend les commandes de
/// l'invité grâce à un jeton à usage unique.
class AuthRepository {
  AuthRepository(this._auth, [this._rpc]);

  final GoTrueClient _auth;

  /// Appel des fonctions serveur (reprise des commandes d'invité) ; absent dans certains tests.
  final Future<dynamic> Function(String fn, [Map<String, dynamic>? params])? _rpc;

  /// Mot de passe choisi pendant la création du compte d'un invité, gardé en mémoire seulement jusqu'à la
  /// confirmation de l'e-mail (jamais enregistré sur le téléphone).
  String? _pendingPassword;

  Session? get currentSession => _auth.currentSession;
  Stream<AuthState> get changes => _auth.onAuthStateChange;

  /// Session invitée (connexion anonyme).
  bool get isGuest => _auth.currentUser?.isAnonymous ?? false;

  /// Création du compte en attente de confirmation de l'e-mail.
  bool get linkPending => _pendingPassword != null;

  Future<void> signInAsGuest() => _guard(() async {
    await _auth.signInAnonymously();
  });

  Future<void> signUp({required String email, required String password}) => _guard(() async {
    if (isGuest) {
      // Invité : on relie l'e-mail à la session existante pour garder ses commandes.
      _pendingPassword = password;
      await _auth.updateUser(
        UserAttributes(email: email.trim(), data: {'terms_version': Env.termsVersion, 'mm_linking': true}),
        emailRedirectTo: Env.authRedirect,
      );
      return;
    }
    await _auth.signUp(
      email: email.trim(),
      password: password,
      emailRedirectTo: Env.authRedirect,
      data: {'terms_version': Env.termsVersion},
    );
  });

  /// Après la confirmation de l'e-mail d'un invité : pose le mot de passe choisi. Renvoie false si le compte
  /// vient d'être confirmé mais que le mot de passe n'est plus connu (application relancée) : il faut alors le
  /// redemander.
  Future<bool?> completeGuestLink() async {
    final user = _auth.currentUser;
    if (user == null || user.isAnonymous || user.email == null) return null;
    final pending = _pendingPassword;
    final wasLinking = pending != null || (user.userMetadata?['mm_linking'] == true);
    if (!wasLinking) return null;
    if (pending == null) return false;
    _pendingPassword = null;
    await _guard(() async => _auth.updateUser(UserAttributes(password: pending, data: {'mm_linking': null})));
    return true;
  }

  Future<void> signIn({required String email, required String password}) => _guard(() async {
    String? handoff;
    if (isGuest && _rpc != null) {
      try {
        handoff = await _rpc('guest_handoff') as String?;
      } catch (_) {
        // Sans jeton, la connexion se fait quand même ; les commandes restent retrouvables par numéro.
      }
    }
    await _auth.signInWithPassword(email: email.trim(), password: password);
    if (handoff != null) {
      try {
        await _rpc!('claim_guest', {'p_token': handoff});
      } catch (_) {}
    }
  });

  Future<void> resendVerification(String email) => _guard(() async {
    if (isGuest) {
      await _auth.resend(type: OtpType.emailChange, email: email.trim(), emailRedirectTo: Env.authRedirect);
      return;
    }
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
