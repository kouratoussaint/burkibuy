# Application Android MON MOOD. (Flutter)

Application client avec module d'administration réservé à l'équipe (décision D3). Android 8.0 minimum.

## Prérequis

- Flutter stable 3.50 ou plus récent (Dart 3.14)
- Android SDK (pour compiler et lancer sur un appareil)

## Configuration

Créer `env/dev.json` à partir de `env/example.json` (fichier ignoré par Git) :

```json
{
  "SUPABASE_URL": "https://<project-ref>.supabase.co",
  "SUPABASE_PUBLISHABLE_KEY": "<clé publique du projet>"
}
```

Seules l'URL et la clé publique sont embarquées. Aucune clé secrète ni `service_role` dans l'application.

## Commandes

```bash
flutter pub get
flutter run --dart-define-from-file=env/dev.json      # sur l'appareil connecté
flutter analyze                                        # analyse statique
flutter test                                           # tests unitaires et widgets
flutter build apk --release --dart-define-from-file=env/dev.json
```

Après toute modification de `packages/design_tokens/tokens.json` : `node ../../scripts/generate-tokens.mjs` depuis la racine.

## Structure

```text
lib/
  core/            configuration, session chiffrée, accès Supabase, routeur
  design_system/   tokens générés, thème Thème B, composants (bouton, champ, bandeau, logo)
  features/
    auth/          splash, présentation, inscription, vérification, connexion,
                   mot de passe oublié, nouveau mot de passe
    home/          coquille de navigation (Accueil, Boutique, Créer, Commandes, Profil)
```

## Points d'attention

- **Logo** : `assets/brand/logo.png` n'est pas encore fourni. Un emplacement neutre s'affiche à la place ; le logo n'est jamais redessiné.
- **Liens d'e-mail** : les liens de vérification et de réinitialisation ouvrent l'application via `monmood://auth-callback`. Cette URL doit être autorisée dans Supabase (Authentication > URL Configuration).
- **Session** : conservée dans le stockage chiffré Android (flutter_secure_storage).
- **Identifiant d'application** : `bf.monmood.app`, provisoire jusqu'à la création de la fiche Play Store.
