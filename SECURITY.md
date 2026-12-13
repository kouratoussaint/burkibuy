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

## Signaler une vulnérabilité

Ne pas ouvrir d'issue publique. Écrire en privé au responsable du dépôt via GitHub (« Report a vulnerability » dans l'onglet Security).
