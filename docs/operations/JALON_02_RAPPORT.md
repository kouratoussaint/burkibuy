# Rapport du jalon 2 — Fondations

Date : 13/12/2026 · Branche fusionnée : `j2/fondations` (pull request #1) · Suivi détaillé : `JALON_02_AVANCEMENT.md`.

## Statut

**Livré et fusionné ; démonstration partielle.** Création de compte et connexion confirmées sur téléphone le 13/12/2026. Restent à montrer : compléter le profil, adresses, mot de passe oublié, attribution d'un rôle et apparition du menu Administration, sur le S22 Ultra et l'Itel. Le jalon sera déclaré terminé après cette démonstration.

## Ce qui a été livré

| Domaine | Contenu |
| --- | --- |
| Base de données | Profils, adresses, rôles et permissions (30 permissions, 6 rôles), paramètres, journal d'audit en ajout seul, clés d'idempotence ; RLS partout ; RPC d'administration ; adresse par défaut atomique ; photos de profil (bucket privé `avatars`) ; 49 villes du Burkina |
| Android | Démarrage, présentation, inscription, vérification d'e-mail, connexion, mot de passe oublié et nouveau mot de passe, accueil à 5 onglets, Compléter mon profil, Mes adresses, Nouvelle adresse, onglet Profil, administration des utilisateurs et rôles |
| Admin Web | Connexion, menu selon les permissions, Utilisateurs & Rôles, pages « à venir » |
| Interface | Design System Thème B (tokens partagés), logo officiel, règles UI-01 (tuiles blanches), UI-02 (barre d'actions), UI-04 (toasts en haut) |
| E-mails | 8 modèles HTML Supabase Auth (`docs/email/`) |
| Industrialisation | CI base, mobile, Web, sécurité ; déploiement des migrations (`deploy/staging`) ; APK de test publié automatiquement |

## Commandes

```bash
# Base : tests locaux (Postgres 16 + pgTAP)
bash scripts/db-test-local.sh
# Base : appliquer les migrations sur staging (GitHub Actions)
git push origin HEAD:deploy/staging
# Android
cd apps/mobile && flutter run --dart-define-from-file=env/dev.json
# Admin Web
cd apps/admin_web && pnpm install && pnpm dev
# APK de test (GitHub Actions, release apk-staging)
git push origin HEAD:build/apk-staging
# Générateurs
node scripts/generate-tokens.mjs [--check]
node scripts/generate-email-templates.mjs [--check]
```

## Variables d'environnement (noms seulement)

| Où | Variables |
| --- | --- |
| GitHub, environnement `staging` | `SUPABASE_ACCESS_TOKEN`, `SUPABASE_PROJECT_REF`, `SUPABASE_DB_PASSWORD`, `VITE_SUPABASE_URL`, `VITE_SUPABASE_PUBLISHABLE_KEY` |
| Android (`env/dev.json`, non commité) | `SUPABASE_URL`, `SUPABASE_PUBLISHABLE_KEY` ; `SHOW_ERROR_DETAILS` (APK de test uniquement) |
| GitHub (déploiement de l'admin Web, à venir) | `FTP_HOST`, `FTP_USER`, `FTP_PASSWORD`, `FTP_TARGET_DIR` |
| Admin Web (`.env.local`, non commité) | `VITE_SUPABASE_URL`, `VITE_SUPABASE_PUBLISHABLE_KEY` |

Aucune clé `service_role` ni secrète dans les applications.

## Tests à la clôture

| Suite | Résultat |
| --- | --- |
| Base (pgTAP) | 57 / 57 (identité et RLS, adresses et photos, villes) |
| Android (flutter test) | 60 / 60, analyse statique sans remarque |
| Admin Web (Vitest) | 9 / 9, typecheck et lint propres |
| CI GitHub | ci-db, ci-mobile, ci-web, security : vertes |

## Incidents corrigés pendant le jalon

| Incident | Cause | Correction |
| --- | --- | --- |
| « Une erreur est survenue » à l'inscription (APK) | Permission Internet absente en release | Permission ajoutée, test sur le manifeste |
| Toujours la même erreur | URL Supabase enregistrée avec `/rest/v1/` | Adresse réduite à l'origine dans les applis, test |
| Construction APK échouée | Plantage de l'outil lint Android sur un plugin | Lint vital désactivé pour les plugins tiers |

## Limites connues

- Admin Web non déployé : sous-domaine FasoSoft à décider (T7).
- Icône Android encore générique : symbole carré du logo à fournir.
- CGU et politique de confidentialité : liens présents, textes à fournir (J1).
- APK de test signé avec une clé de test différente à chaque construction : désinstaller avant de réinstaller.
- Modèles d'e-mails à coller dans le tableau de bord Supabase ; suivi des clics Brevo à désactiver.

## Suite

Jalon 3 — Catalogue et stock : lot 3.1 (base du catalogue) démarré le 13/12/2026.

> **Mise à jour 2026-12-16 — console servie dans un sous-dossier.** Si l'adresse de la console n'est pas la racine du
> site (ex. `https://exemple.com/admin/`), le build doit connaître ce chemin, sinon la page reste blanche (fichiers
> `/assets/…` introuvables). Renseigner la variable d'environnement GitHub `ADMIN_WEB_BASE_PATH` (ex. `/admin/`) ou
> l'option `base_path` du workflow `deploy`. Vide : racine `/`. Le routeur et les logos de paiement suivent ce chemin.
