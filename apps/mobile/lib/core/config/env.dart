/// Configuration injectée à la compilation, jamais commitée :
/// `flutter run --dart-define-from-file=env/dev.json`
/// (voir env/example.json). Seules l'URL du projet et la clé publique (publishable)
/// sont présentes dans l'application ; aucune clé secrète ni service_role.
abstract final class Env {
  static const supabaseUrl = String.fromEnvironment('SUPABASE_URL');

  /// Adresse du projet réduite à `https://<ref>.supabase.co` : une URL copiée avec un
  /// chemin (ex. `/rest/v1/`) rendait toutes les requêtes invalides (404, 13/12/2026).
  static String get supabaseOrigin => projectOrigin(supabaseUrl);
  static const supabasePublishableKey = String.fromEnvironment('SUPABASE_PUBLISHABLE_KEY');

  /// Lien profond utilisé dans les e-mails de vérification et de réinitialisation.
  static const authRedirect = 'burkibuy://auth-callback';

  /// Version des CGU et de la politique de confidentialité de l'APK (la plus récente de docs/legal, vérifié par un
  /// test) : repli si la version publiée en base (legal.terms_version, P2-D) ne peut pas être lue.
  static const termsVersion = '2026-12-25.3';

  /// APK de test uniquement (`--dart-define=SHOW_ERROR_DETAILS=true`) : ajoute le code
  /// technique sous les messages d'erreur pour le diagnostic. Jamais en production.
  static const showErrorDetails = bool.fromEnvironment('SHOW_ERROR_DETAILS');

  /// Description non secrète de la configuration (hôte + type de clé), pour le diagnostic.
  static String get diagnostic {
    final host = Uri.tryParse(supabaseUrl)?.host ?? '?';
    final key = supabasePublishableKey;
    final kind = key.startsWith('sb_publishable_')
        ? 'publishable'
        : key.startsWith('eyJ')
        ? 'anon (ancienne)'
        : key.startsWith('sb_secret_')
        ? 'SECRÈTE'
        : 'inconnue';
    return 'serveur=${host.isEmpty ? supabaseUrl : host}, clé=$kind';
  }

  static bool get isConfigured => supabaseUrl.isNotEmpty && supabasePublishableKey.isNotEmpty;
}

/// `https://x.supabase.co/rest/v1/` → `https://x.supabase.co` ; espaces retirés.
String projectOrigin(String url) {
  final uri = Uri.tryParse(url.trim());
  if (uri == null || !uri.hasScheme || uri.host.isEmpty) return url.trim();
  return uri.origin;
}
