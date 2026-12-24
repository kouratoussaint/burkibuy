# MON MOOD. — Arbitrages du 13 décembre 2026

Ce document complète et modifie [le rapport d'architecture](RAPPORT_PHASE1_ARCHITECTURE.md). En cas d'écart, il prévaut. L'architecture a été validée explicitement le 13 décembre 2026.

## Décisions d'architecture

| # | Choix | Conséquence |
| --- | --- | --- |
| D1 | Logo orange et noir du Design System Thème B, seul utilisé partout | Fichiers violets écartés ; fichier source à fournir (T8) |
| D2 | Texte #111827 sur orange #FF7A00 et sur vert #10B981 | Tous les composants Flutter et React |
| D3 | Un seul APK, module admin selon permissions serveur | — |
| D4 | Tarification en PL/pgSQL appelée en RPC | ADR-008 accepté |
| D5 | Paquet de production au MVP (manifeste mm + sources + aperçus) | Export final après audit atelier (ADR-005) |
| D6 | Push par Firebase Cloud Messaging + notifications in-app | Projet Firebase à créer avant J6 |
| D7 | SMTP dédié : Brevo, domaine fasosoft.com | Nom d'expéditeur « MON MOOD. » ; SPF/DKIM à configurer |
| D8 | Mot de passe : 8 caractères min, 1 majuscule, 1 minuscule, 1 chiffre | App + Supabase Auth |
| D9 | Stock quantitatif retenu au MVP | Module Stock (stock_levels, stock_movements) ; règles en attente de S1 à S5 |
| D10 | Écran « Compléter mon profil » décliné en Thème B | Maquette validée le 13/12/2026 (planche 01 + tuiles blanches) ; devient la règle UI-01/UI-02 |
| D11 | Prototype 3D après l'éditeur 2D | J5 séquentiel ; planning total ≈ 31 à 43 semaines |

## Informations reçues

- Appareils de test : Samsung Galaxy S22 Ultra (Android 16) ; appareil modeste de référence : Itel, Android 12, 32 Go.
- Version Android minimale supportée : Android 8.0 (API 26).
- Supabase : projet gratuit pour dev et staging ; plan payant avant la production.
- Dépôt : kouratoussaint/monmood, public par choix.
- Admin Web : hébergement mutualisé FasoSoft, déploiement FTP ; sous-domaine à décider avant le premier déploiement.
- Adresse : ville, quartier, secteur, repère (pas de GPS).
- Rôles : super admin, manager, designer, production, livraison, caissier (+ client).

## Questions ouvertes

- S1 à S5 : règles du stock (objets suivis, réservation, stock insuffisant, lieux, alertes).
- Sous-domaine de l'admin Web.
- Fichier source du logo (T8).

## Règle d'interface ajoutée le 13/12/2026

**UI-01 — Tuiles blanches** (et UI-02 — barre d'actions en bas), demandée par le porteur du projet après validation de la maquette : toute section de contenu est posée sur une tuile blanche sur le fond `#F9FAFB`. Détail et tokens : `docs/ux/REGLES_UI.md`. S'applique à l'application Android et à l'admin Web.

## Réponses stock (13/12/2026, jalon 3)

| # | Question | Réponse |
| --- | --- | --- |
| S1 | Périmètre du stock | Les articles (vierges), par variante. Pas de consommables. |
| S2 | Réservation à la confirmation, sortie au lancement en production | Oui |
| S3 | Stock insuffisant : commande bloquée ou acceptée avec délai ? | **B** : commande acceptée avec un délai plus long ; l'atelier est alerté pour se réapprovisionner |
| S4 | Un seul lieu de stockage | Oui |
| S5 | Alerte de réapprovisionnement par variante | Oui |

## Logo officiel (T8, 13/12/2026)

Reçu et intégré sans retouche (`docs/brand/`). Fond blanc opaque : posé sur une tuile blanche sur fond sombre. Restent souhaités : version à fond transparent et symbole carré pour l'icône Android.

## Règle de fusion (13/12/2026)

Le porteur de projet demande que les pull requests soient fusionnées dès que tout est vert (CI et tests), sans attendre une validation manuelle supplémentaire. La démonstration sur appareil reste nécessaire pour déclarer un jalon terminé.

## D12 — Modèles commandables sans personnalisation (14/12/2026)

Décision du porteur de projet : un client peut commander un **modèle prédéfini tel quel**, sans le modifier ; certains modèles ne sont **pas personnalisables du tout**.

- Chaque modèle porte un réglage de personnalisation : « personnalisable » (boutons « Commander » et « Personnaliser ») ou « non personnalisable » (bouton « Commander » seul). **Libellé validé : « Commander »** (pas « Commander tel quel »).
- Un modèle commandé tel quel suit le parcours normal : devis serveur, contrôle technique, **revue humaine obligatoire**, production (Lot 07 §10).
- Hors périmètre de cette décision : la vente d'articles vierges ou finis sans aucun marquage (non demandée).
- Impacts : lot 4.6 (modèles prédéfinis), jalon 6 (commande d'un modèle sans création modifiée).

## M13 et M14 — validés le 14/12/2026

Polices et règles d'import validées sans modification : `docs/architecture/PROPOSITION_M13_M14.md`.

## Décisions après le lot 4.5 (14/12/2026)

| # | Question | Réponse | Mise en œuvre |
| --- | --- | --- | --- |
| C1 | Stockage des brouillons sur le téléphone | « Adopte le mieux adapté » | Fichiers JSON (un par création, écriture atomique) retenus pour les brouillons. Peu de documents, lus en entier, aucune requête. Voir ADR-006. |
| C2 | Brouillons hors du journal d'audit (versions inaltérables) | OK | Pas de changement. |
| C3 | Produit ayant des créations de clients | Supprimable par l'admin | La règle du jalon 3 reste : on archive un produit publié, on ne supprime qu'un brouillon. Les créations et leurs versions sont **conservées** et marquées « Article retiré » : le client les consulte et les supprime, sans pouvoir les modifier. Les futures commandes gardent ainsi leurs versions. Migration `20261214170000_creations_article_retire.sql`. |
