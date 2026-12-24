# Jalon 2 — Fondations et authentification : point d'avancement

Date : 13 décembre 2026 · Branche : `j2/fondations` · Statut : **en cours** (pas encore déclaré terminé)

## Livré

| Domaine | Contenu | Vérification |
| --- | --- | --- |
| Dépôt | README, SECURITY, `.env.example`, ADR-001 à 014, rapport d'architecture validé, arbitrages, documents de référence | — |
| Base | Schéma `private`, profils, adresses (ville, quartier, secteur, repère), paramètres, 30 permissions, 6 rôles, matrice validée, audit en ajout seul, RPC d'administration, bootstrap du premier super admin | 41 tests pgTAP verts (local) |
| Auth Supabase | Vérification d'e-mail obligatoire, mot de passe D8, renvoi limité à 60 s, lien profond `monmood://auth-callback` | Config locale |
| Design tokens | Source JSON unique → Dart + CSS, vérification `--check` | Généré et vérifié |
| Mobile | Thème B, polices Poppins/Inter, composants, 6 écrans d'auth + nouveau mot de passe, session chiffrée, coquille 5 onglets, bouton retour ; module admin (14 modules filtrés par permissions) et Utilisateurs & Rôles (recherche différée, rôles cumulables, suspension, pagination) | 40 tests Flutter verts, analyse sans remarque |
| Admin Web | Connexion, refus des comptes sans rôle, menu filtré (14 modules), Utilisateurs & Rôles (recherche, rôles cumulables, suspension) | Typage strict, lint propre, 8 tests verts, build OK |
| CI | ci-db (Supabase réel + pgTAP + lint), ci-mobile, ci-web, gitleaks, déploiement | Workflows CI : s'exécuteront à l'ouverture de la pull request |
| Déploiement base | Les 2 migrations appliquées au projet Supabase « Mon Mood » le 13/12/2026 via la branche `deploy/staging` (CLI 3.6.0, aperçu puis application) | `supabase migration list --remote` : 2 migrations enregistrées |

## Commandes

```bash
# Base (sans Docker)
PGHOST=/var/run/postgresql PGUSER=postgres scripts/db-test-local.sh
# Base (avec Docker, méthode CI)
npx supabase@2 start && npx supabase@2 db reset && npx supabase@2 test db

# Mobile
cd apps/mobile && flutter test && flutter run --dart-define-from-file=env/dev.json

# Admin Web
cd apps/admin_web && pnpm install && pnpm test && pnpm dev

# Tokens
node scripts/generate-tokens.mjs

# Appliquer les migrations à staging (GitHub Actions, workflow deploy)
git push origin HEAD:deploy/staging

# APK de démonstration relié à staging (workflow apk-staging, artefact téléchargeable)
git push origin HEAD:build/apk-staging
```

## Variables d'environnement (noms seulement)

- Mobile : `SUPABASE_URL`, `SUPABASE_PUBLISHABLE_KEY` (fichier `apps/mobile/env/dev.json`).
- Admin Web : `VITE_SUPABASE_URL`, `VITE_SUPABASE_PUBLISHABLE_KEY` (fichier `apps/admin_web/.env.local`).
- Déploiement (secrets GitHub) : `SUPABASE_ACCESS_TOKEN`, `SUPABASE_PROJECT_REF`, `SUPABASE_DB_PASSWORD`, `FTP_HOST`, `FTP_USER`, `FTP_PASSWORD`, `FTP_TARGET_DIR`.

## Reste à faire pour clore le jalon 2

1. ~~Validation de la maquette « Compléter mon profil » et adresses (D10).~~ Validée le 13/12/2026 (planche 01 + tuiles blanches) ; règle UI-01/UI-02 ajoutée (`docs/ux/REGLES_UI.md`). Écrans implémentés ; migration `20261213170000_adresses_defaut_et_avatars` à appliquer en staging.
2. Pull request ouverte et CI verte sur GitHub (dont tests pgTAP sur la vraie stack Supabase).
3. ~~SMTP Brevo et URL de redirection `monmood://auth-callback` configurés dans le tableau de bord Supabase, premier super admin créé (`private.bootstrap_super_admin`).~~ Fait le 13/12/2026.
4. Démonstration sur le Samsung S22 Ultra et l'Itel (Android 12) : inscription, vérification, connexion, menus selon le rôle.

## Lot « Profil et adresses » (13/12/2026)

- Base : `set_default_address` (changement d'adresse par défaut en une seule instruction, refus si l'adresse n'est pas la sienne), première adresse automatiquement par défaut, bucket privé `avatars` (2 Mo, JPEG/PNG/WebP, un dossier par client), chemin de photo contrôlé. 14 tests pgTAP (55 au total).
- Android : Compléter mon profil (proposé une fois par lancement tant que le profil est incomplet ; « Plus tard » permis), Mes adresses (suppression confirmée), Nouvelle adresse / Modifier, onglet Profil sur tuiles. 50 tests Flutter.
- Le profil complet sera **exigé côté serveur** au moment de la commande (RPC de commande, jalon 6), pas seulement dans l'interface.

## Limites connues

- Villes (décision du 13/12/2026 : « toutes les villes du Burkina ») : les 49 communes urbaines, Ouagadougou et Bobo-Dioulasso en tête, dans le paramètre public `address.cities` (migration `20261213180000_villes_burkina`). « Autre localité » ouvre une saisie libre pour les communes rurales et villages. La liste reste modifiable par un administrateur (settings.manage) sans nouvelle version.

- Logo : emplacement neutre tant que le fichier officiel n'est pas fourni (T8).
- Visuels de la présentation : illustrations neutres en attendant les images officielles.
- CGU et politique de confidentialité : liens présents, textes à rédiger (J1).
- Écran « Nouveau mot de passe » : absent des maquettes, construit avec les composants validés ; à valider visuellement.
- Identifiant Android `bf.monmood.app` provisoire (T6).
- APK non compilé localement (pas de SDK Android dans l'environnement de travail) : la CI le compile.
- Bundle de l'admin Web > 500 Ko : découpage par module prévu quand les modules arriveront.

## Clôture

Rapport de jalon : `JALON_02_RAPPORT.md` (13/12/2026).
