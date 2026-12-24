# Sécurité

## Règles du dépôt

Ce dépôt est **public**. Il ne doit contenir aucun secret :

- jamais de clé `service_role`, de mot de passe de base, d'identifiant SMTP, FTP ou Firebase ;
- les secrets vivent dans les variables d'environnement GitHub (environnements `staging` et `production`) et dans les secrets des Edge Functions Supabase ;
- `.env.example` ne liste que des **noms** de variables ;
- la CI exécute `gitleaks` sur chaque pull request.

Les clients (Android et Web) n'utilisent que l'URL du projet Supabase et sa clé publique (`publishable`, ou `anon` sur les anciens projets), conçue pour être publique : la sécurité repose sur la RLS et les fonctions RPC côté serveur.

## Principes appliqués

- RLS activée sur toutes les tables du schéma `public`, refus par défaut.
- Permissions vérifiées côté serveur (`private.has_permission`), jamais à partir d'une donnée envoyée par l'application.
- Écritures critiques uniquement par fonctions RPC `SECURITY DEFINER` avec `search_path` vide.
- Journal d'audit en ajout seul pour les actions sensibles (rôles, prix, statuts, paiements).
- Fichiers privés servis par URL signée de courte durée.
- Audit du 19/12/2026, lot S1 (D114) :
  - fonctions serveur (`push-sender`, `admin-mailer`) réveillées seulement par la base, avec un secret interne (en-tête `x-mm-wake`) ;
  - hors super administrateur, on ne donne ou ne retire que des permissions et des rôles dont on a tous les droits ;
  - aucun droit TRUNCATE, REFERENCES ou TRIGGER pour les rôles de l'API ; les stockages publics ne se listent pas ;
  - limites d'abus : imports d'images (100 par 24 h, abandonnés effacés), codes promo (10 essais par heure par compte,
    30 par connexion, code vérifié obligatoire pour commander), tendances (une recherche par appareil et par jour,
    mots trouvant un article) ; l'adresse IP n'est jamais enregistrée, seulement une clé hachée qui change chaque jour ;
  - console : politique de contenu (CSP), HTTPS imposé (HSTS), fonctions du navigateur coupées ;
  - Android : aucune sauvegarde des données de l'application, APK de diffusion toujours signé avec la clé BurkiBuy ;
  - CI : actions GitHub figées par empreinte, mises à jour proposées chaque mois par Dependabot ;
  - mot de passe changé seulement dans les 24 h qui suivent une connexion, sinon avec le code reçu par e-mail
    (`secure_password_change`, réglé à chaque déploiement, D115).

## Signaler une vulnérabilité

Ne pas ouvrir d'issue publique. Écrire en privé au responsable du dépôt via GitHub (« Report a vulnerability » dans l'onglet Security).
