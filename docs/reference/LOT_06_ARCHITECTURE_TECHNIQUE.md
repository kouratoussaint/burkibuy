# LOT 06 — Architecture technique MON MOOD
Version 1.0 — Document de référence

## 1. Objectif
Définir une architecture commune à l'application Flutter Android, à l'administration React Web et aux services backend. La logique métier ne doit pas être dupliquée dans les interfaces.

## 2. Stack cible
- Flutter/Dart : application Android client + espace admin autorisé.
- React/TypeScript/Vite : administration Web.
- Supabase : Auth, PostgreSQL, Storage, Realtime si nécessaire, Edge Functions.
- Git/GitHub : versionnement, issues, revues et releases.
- GitHub Actions : analyse statique, tests, builds et déploiements contrôlés.

Toute substitution doit être motivée par une ADR (Architecture Decision Record) et validée avant implémentation.

## 3. Architecture logique
1. Présentation : widgets Flutter et composants React.
2. Application : cas d'utilisation, orchestration et validation de flux.
3. Domaine : entités, règles métier, statuts, calculs indépendants des frameworks.
4. Données : dépôts, DTO, clients Supabase, stockage et synchronisation.
5. Backend : fonctions sécurisées, transactions SQL/RPC, politiques RLS et audit.

Les interfaces ne peuvent pas décider seules d'un prix, d'une permission, d'une transition de commande ou d'une validation de production.

## 4. Organisation du dépôt proposée
```text
mon-mood/
  apps/
    mobile/
      lib/core/  lib/design_system/  lib/features/
      test/  integration_test/  assets/
    admin_web/
      src/app/ src/features/ src/components/ src/services/
      tests/
  packages/
    api_contracts/
    design_tokens/
  supabase/
    migrations/ functions/ tests/ seed.sql config.toml
  docs/
    product/ ux/ architecture/ api/ security/ operations/ adr/
  .github/workflows/
  scripts/
  .env.example  .gitignore  README.md  SECURITY.md
```

## 5. Modules backend
- identity/profiles/addresses
- roles/permissions
- catalog/categories/products/variants/availability
- personalization/zones/templates/creations/assets
- pricing/rule_versions/quotes
- cart/orders/order_items/order_events/change_requests
- technical_checks/human_reviews
- production_jobs/production_files/quality_checks
- delivery_zones/deliveries
- payments/receipts
- notifications
- audit_logs

## 6. Données et relations principales
Tables de départ à détailler en migrations :
- `profiles` lié à `auth.users` (nom, prénom, WhatsApp, avatar, état).
- `roles`, `permissions`, `user_roles`, `role_permissions`.
- `addresses` lié au profil.
- `categories`, `products`, `product_variants`, `product_availability`.
- `personalization_zones` liées au produit/variante ; mesures en mm et coordonnées normalisées.
- `templates`, `template_versions`, `template_assets`.
- `creations`, `creation_versions`, `creation_elements`, `creation_assets`.
- `pricing_rule_sets`, `pricing_rules`, `price_quotes`.
- `orders`, `order_items`, `order_events`, `change_requests`.
- `technical_checks`, `human_reviews`.
- `production_jobs`, `production_files`, `quality_checks`.
- `delivery_zones`, `deliveries`.
- `payments`, `payment_receipts`.
- `notifications`, `audit_logs`.

Toutes les tables métier doivent avoir des identifiants stables, dates de création/modification, relations explicites et contraintes d'intégrité. Prévoir archivage logique lorsque nécessaire ; ne pas supprimer l'historique de commandes ou de production.

## 7. Sécurité
- Activer RLS sur toutes les tables exposées.
- Politique par défaut : refus ; ouvrir explicitement les accès nécessaires.
- Les clients accèdent uniquement à leurs profils, adresses, créations et commandes.
- Les rôles administratifs sont vérifiés côté serveur à partir d'une source fiable, jamais d'un champ envoyé par l'application.
- Les opérations sensibles passent par Edge Functions ou RPC avec contrôle d'autorisation et validation.
- `service_role` uniquement dans l'environnement serveur, jamais dans Flutter, React ou dépôt.
- Fichiers privés ; accès par autorisation et URL signée à durée limitée.
- Limiter taille, type MIME et fréquence des uploads ; vérifier les fichiers côté serveur.
- Journaliser les changements administratifs, tarifs, permissions, statuts et paiements.
- Secrets dans les variables sécurisées des environnements ; rotation documentée.

## 8. Opérations transactionnelles
Le calcul de prix, la création de commande, l'application d'une version tarifaire, les transitions d'état et l'enregistrement d'un encaissement doivent être atomiques lorsque plusieurs écritures sont nécessaires. Utiliser des clés d'idempotence pour éviter les doublons lors de reprises réseau.

Une commande conserve un instantané du prix, des règles/version, des variantes, du design validé et des coordonnées de production nécessaires.

## 9. Stockage
Séparer les espaces :
- ressources publiques du catalogue (si publiées) ;
- imports clients privés ;
- brouillons et versions de créations ;
- fichiers de production privés ;
- exports administratifs.

Ne jamais utiliser un chemin fourni directement par le client comme autorisation. Vérifier propriétaire, rôle et relation à la commande.

## 10. Réseau et mode dégradé
- Cache du catalogue et des images avec stratégie de fraîcheur.
- Sauvegarde locale chiffrée si des données personnelles sensibles sont conservées localement.
- Brouillons locaux avec synchronisation et gestion de conflits.
- États de synchronisation visibles.
- Pas de confirmation de commande, validation de prix ou encaissement hors ligne.
- Requêtes idempotentes et reprise après timeout.

## 11. Environnements et CI/CD
Environnements distincts : développement, staging, production. Migrations revues et appliquées de façon contrôlée. CI : formatage, lint, analyse statique, tests unitaires, tests d'intégration, tests RLS, build Android et build Web. Déploiement production soumis à validation manuelle.

## 12. Tests
- Domaine : règles de prix, statuts, compatibilité zones/techniques.
- API : autorisations, transactions, idempotence, validation.
- RLS : accès propriétaire, accès admin, refus inter-comptes.
- Flutter/React : tests composants et navigation.
- E2E : inscription, création, commande, suivi, administration.
- Performance : téléphones d'entrée de gamme, réseau lent/intermittent, fichiers volumineux.
- Sécurité : secrets, uploads, accès croisés, rôles falsifiés.

## 13. Points techniques non décidés
Moteur 3D, fournisseur/format des modèles 3D, logiciel atelier, formats d'impression, éventuelle intégration de paiement, politique de stock. Les décisions doivent être documentées dans `docs/adr/` après prototype ou validation métier.
