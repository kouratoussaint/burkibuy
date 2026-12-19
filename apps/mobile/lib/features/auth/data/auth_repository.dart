import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/config/env.dart';

/// Erreur d'authentification présentée à l'utilisateur, en français clair.
class AuthFailure implements Exception {
  const AuthFailure(this.userMessage, {this.emailNotConfirmed = false, this.reauthRequired = false, this.detail});

  /// Message des maquettes (planche 11).
  final String userMessage;
  final bool emailNotConfirmed;

  /// Lot S1 (F3) : changer le mot de passe demande le code envoyé par e-mail (session de plus de 24 h).
  final bool reauthRequired;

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
/// passe est posé une fois l'e-mail confirmé. Se connecter à un compte existant ne rattache rien.
class AuthRepository {
  AuthRepository(this._auth, [this._termsVersion]);

  final GoTrueClient _auth;
  final Future<String?> Function()? _termsVersion;

  /// Version des CGU et de la confidentialité acceptée à l'inscription : celle publiée, sinon celle de l'APK.
  Future<String> _terms() async {
    try {
      return await _termsVersion?.call() ?? Env.termsVersion;
    } catch (_) {
      return Env.termsVersion;
    }
  }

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
    final terms = await _terms();
    if (isGuest) {
      // Invité : on relie l'e-mail à la session existante pour garder ses commandes.
      _pendingPassword = password;
      await _auth.updateUser(
        UserAttributes(email: email.trim(), data: {'terms_version': terms, 'mm_linking': true}),
        emailRedirectTo: Env.authRedirect,
      );
      return;
    }
    await _auth.signUp(
      email: email.trim(),
      password: password,
      emailRedirectTo: Env.authRedirect,
      data: {'terms_version': terms},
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
    try {
      await _guard(() async => _auth.updateUser(UserAttributes(password: pending, data: {'mm_linking': null})));
    } on AuthFailure catch (e) {
      // Lot S1 (F3) : session invitée ouverte depuis plus de 24 h → l'écran « Nouveau mot de passe » le redemande,
      // avec le code envoyé par e-mail.
      if (e.reauthRequired) return false;
      rethrow;
    }
    return true;
  }

  /// Connexion à un compte. Une session invitée en cours est simplement remplacée : ses commandes restent des
  /// commandes d'invité (retrouvables par numéro + WhatsApp), rien n'est rattaché au compte (16/12/2026).
  Future<void> signIn({required String email, required String password}) => _guard(() async {
    await _auth.signInWithPassword(email: email.trim(), password: password);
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

  /// [code] : code de vérification reçu par e-mail, demandé quand la session a plus de 24 h (lot S1, F3).
  Future<void> updatePassword(String password, {String? code}) => _guard(() async {
    await _auth.updateUser(UserAttributes(password: password, nonce: code, data: {'mm_linking': null}));
  });

  /// Envoie le code de vérification à l'adresse e-mail du compte (lot S1, F3).
  Future<void> sendReauthCode() => _guard(() => _auth.reauthenticate());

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
    case 'reauthentication_needed':
      return const AuthFailure(
        'Pour votre sécurité, saisissez le code envoyé à votre adresse e-mail.',
        reauthRequired: true,
      );
    case 'reauthentication_not_valid':
      return const AuthFailure('Code incorrect ou expiré. Demandez un nouveau code.', reauthRequired: true);
    case 'same_password':
      return const AuthFailure('Choisissez un mot de passe différent de l\'ancien.');
    default:
      return AuthFailure('Une erreur est survenue. Réessayez.', detail: detail);
  }
}
