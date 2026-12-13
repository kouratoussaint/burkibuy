# Base de données MON MOOD. (Supabase)

Toute la logique métier et la sécurité vivent ici : tables, contraintes, politiques RLS et fonctions RPC (ADR-001, ADR-002).

## Contenu

| Dossier | Rôle |
| --- | --- |
| `migrations/` | Une migration par changement, horodatée. Une migration fusionnée n'est jamais modifiée : on en ajoute une nouvelle. |
| `tests/database/` | Tests pgTAP : matrice RLS, RPC, audit. |
| `config.toml` | Configuration locale (Auth : vérification d'e-mail obligatoire, mot de passe D8). |

## Lancer les tests

Avec Docker (méthode de référence, utilisée par la CI) :

```bash
npx supabase@3 start
npx supabase@3 db reset      # applique toutes les migrations
npx supabase@3 test db       # exécute les tests pgTAP
```

Sans Docker (PostgreSQL 15+ et pgTAP installés localement) :

```bash
PGHOST=/var/run/postgresql PGUSER=postgres scripts/db-test-local.sh
```

Ce script utilise une émulation minimale de Supabase (`scripts/sql/supabase_emulation.sql`) qui n'est jamais déployée.

## Déployer sur le projet Supabase

```bash
npx supabase@3 login
npx supabase@3 link --project-ref <SUPABASE_PROJECT_REF>
npx supabase@3 db push --remote
```

En régime normal, ce sont les workflows GitHub Actions qui appliquent les migrations (staging à la fusion sur `main`, production sur validation manuelle).

## Après le premier déploiement

1. **SMTP (ADR-013)** — Authentication > SMTP Settings : hôte `smtp-relay.brevo.com`, port 587, identifiants Brevo, expéditeur « MON MOOD. » sur le domaine fasosoft.com. Authentifier le domaine dans Brevo (SPF, DKIM).
2. **Mot de passe (D8)** — Authentication > Providers > Email : longueur minimale 8, exigences « minuscules, majuscules, chiffres » ; « Confirm email » activé.
3. **Redirections** — Authentication > URL Configuration : ajouter `monmood://auth-callback` et l'URL de l'admin Web.
4. **Premier super administrateur** — créer son compte dans l'app ou l'admin, confirmer l'e-mail, puis dans l'éditeur SQL :

   ```sql
   select private.bootstrap_super_admin('adresse@exemple.com');
   ```

   La fonction refuse de s'exécuter si un super administrateur existe déjà. Les rôles suivants s'attribuent depuis l'admin (RPC `set_user_roles`).

## Modèle d'autorisation

- Les rôles (`roles`) regroupent des permissions (`permissions`) ; un compte peut cumuler plusieurs rôles (`user_roles`). Le rôle client est implicite.
- `private.has_permission(code)` est la seule source de vérité, lue par les politiques RLS et les RPC. Un compte suspendu perd toutes ses permissions.
- Aucune écriture directe sur `roles`, `role_permissions`, `user_roles` : uniquement via `set_user_roles` et `set_role_permissions`, journalisées dans `private.audit_logs` (ajout seul).
- Le client ne peut modifier que `first_name`, `last_name`, `whatsapp_e164`, `avatar_path` et `preferences` de son profil.

## RPC disponibles (jalon 2)

| Fonction | Permission | Usage |
| --- | --- | --- |
| `my_permissions()` | connecté | Adapter l'interface aux droits de l'utilisateur |
| `set_user_roles(user_id, role_codes[])` | users.manage (super_admin pour le rôle super_admin) | Attribuer des rôles |
| `set_role_permissions(role_code, permission_codes[])` | roles.manage | Ajuster un rôle (sauf super_admin) |
| `set_profile_status(user_id, status)` | customers.manage (users.manage pour l'équipe) | Suspendre ou réactiver un compte |
| `admin_list_users(search, staff_only, limit, offset)` | users.manage | Écran Utilisateurs & rôles |
