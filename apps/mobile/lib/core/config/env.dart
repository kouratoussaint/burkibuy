/// Configuration injectée à la compilation, jamais commitée :
/// `flutter run --dart-define-from-file=env/dev.json`
/// (voir env/example.json). Seules l'URL du projet et la clé publique (publishable)
/// sont présentes dans l'application ; aucune clé secrète ni service_role.
abstract final class Env {
  static const supabaseUrl = String.fromEnvironment('SUPABASE_URL');
  static const supabasePublishableKey = String.fromEnvironment('SUPABASE_PUBLISHABLE_KEY');

  /// Lien profond utilisé dans les e-mails de vérification et de réinitialisation.
  static const authRedirect = 'monmood://auth-callback';

  /// Version des CGU acceptées à l'inscription (à aligner sur app_settings).
  static const termsVersion = '2026-12-13';

  static bool get isConfigured => supabaseUrl.isNotEmpty && supabasePublishableKey.isNotEmpty;
}
