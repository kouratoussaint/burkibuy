# Rapport du jalon 3 — Catalogue et stock

Date : 14/12/2026 · Branches fusionnées : `j3/catalogue-base`, `j3/admin-catalogue-web`, `j3/admin-catalogue-android`, `j3/boutique`, `j3/stock` · Suivi : `JALON_03_AVANCEMENT.md`.

## Statut

**Développé, fusionné, déployé sur staging ; démonstration à faire.** Critère du dossier : un produit créé sur l'admin Web apparaît sur le téléphone en réseau lent.

## Livré

| Lot | Contenu |
| --- | --- |
| 3.1 | Catégories, produits (recherche plein texte en français), variantes taille × couleur, médias, favoris ; RLS ; bucket `catalog-public` |
| 3.2 | Catalogue dans l'admin Web (maquette 09) et dans le module admin Android (motifs ADM-06/08) |
| 3.3 | Boutique client : Accueil, Boutique, recherche, filtres, fiche produit, favoris, consultation hors connexion |
| 3.4 | Stock des articles vierges (S1–S5) : niveaux, journal en ajout seul, entrées, inventaires, seuils, alertes ; réservation / sortie / libération prêtes pour les commandes |

## Commandes

Inchangées depuis le jalon 2 (`docs/operations/JALON_02_RAPPORT.md`) ; migrations : `git push origin HEAD:deploy/staging` ; APK : `git push origin HEAD:build/apk-staging`.

## Variables d'environnement

Ajout : secrets `ANDROID_KEYSTORE_BASE64`, `ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEY_ALIAS` (signature fixe de l'APK, `docs/operations/SIGNATURE_ANDROID.md`).

## Tests à la clôture

| Suite | Résultat |
| --- | --- |
| Base (pgTAP) | 107 / 107 |
| Android | 82 / 82, analyse sans remarque |
| Admin Web | 18 / 18, typecheck et lint propres |
| CI GitHub | ci-db, ci-mobile, ci-web, security : vertes |

## Incidents

| Incident | Correction |
| --- | --- |
| Fusion du lot 3.3 alors que deux tests échouaient (chaîne de commandes non conditionnée) | Correction du défaut réel (carte produit qui débordait) ; fusion désormais conditionnée au succès de toutes les vérifications |
| Styles de texte manquants dans le thème (texte invisible) | Thème complété |
| Lignes à interrupteur sans effet au toucher dans les tuiles | `MmTile` corrigé |

## Limites connues

- Prix « À partir de » : jalon 6 (Tarification). Photo de bannière et images de collections à fournir.
- « Nos collections » attend les modèles prédéfinis (jalon 4).
- Admin Web non hébergé (sous-domaine T7).
