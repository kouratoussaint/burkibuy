# Décisions BurkiBuy

BurkiBuy est une place de marché à plusieurs vendeurs, dérivée de MON MOOD (dépôt kouratoussaint/monmood, copié avec
tout son historique le 24/12/2026). Les décisions de MON MOOD (D1 à D116) et ses rapports sont gardés tels quels dans
[docs/heritage-monmood](../heritage-monmood/) : ils expliquent le code repris, mais ne s'appliquent à BurkiBuy que tant
qu'une décision ci-dessous ne les remplace pas.

## Règles de travail

- Réponses en français ; ne modifier aucune décision validée sans accord ; maquettes d'abord pour tout nouvel écran ;
  ne pas deviner les informations métier ; RLS et permissions côté serveur ; jamais de secrets lus ou exposés.
- Avant livraison : mobile (dart format --page-width 120, tokens --check, analyze, test), Web (typecheck, lint, test,
  build), base (scripts/db-test-local.sh).
- Reprendre une correction de MON MOOD : `git fetch monmood` puis `git cherry-pick <commit>` (historique commun).

| # | Sujet | Décision | Modifiable |
| --- | --- | --- | --- |
| B1 | Création (24/12/2026) | Dépôt `kouratoussaint/burkibuy` = copie de MON MOOD avec son historique ; paquet Android et identifiant `com.fasosoft.burkibuy` ; nom du paquet Dart `burkibuy` ; lien de retour `burkibuy://auth-callback` ; marque « BurkiBuy » partout (écrans, e-mails, notifications, textes juridiques, base) | Non |
| B2 | Marque provisoire (B0) | Logo reçu le 24/12/2026, utilisé comme logo et, sans le texte, comme icône ; couleurs tirées du logo (vert `#306E35` principal, rouge, jaune, bleu) ; slogan provisoire « Les boutiques du Burkina, au même endroit. » (voir docs/brand) | Oui : couleurs, slogan |
| B3 | Services non encore branchés (B0) | Aucun secret MON MOOD n'est repris. Tant que les services BurkiBuy ne sont pas créés : notifications push coupées dans l'application (Firebase vide), tâches planifiées inactives (variable de dépôt `SECRETS_READY`), pas de déploiement. Guide : [DEMARRAGE_SERVICES.md](DEMARRAGE_SERVICES.md) | — |
| B4 | Hérité de MON MOOD, à revoir pour la place de marché | Textes juridiques (édités par FasoSoft, rédigés pour une boutique unique) ; préfixe des numéros de commande `MM-` (réglable dans Paramètres) ; personnalisation des vêtements (en pause, D20) ; modèles 3D de démonstration | À décider |

## Règles de la place de marché (réponses du porteur de projet, 25/12/2026 à 00:53)

Règles validées, pas encore codées. « Console » = réglable par BurkiBuy dans la console.

| # | Sujet | Décision | Modifiable |
| --- | --- | --- | --- |
| B5 | Vendeurs | Inscription libre : la boutique s'ouvre sans validation préalable. Particuliers et entreprises. Un vendeur qui fournit ses pièces (pièce d'identité, ou IFU/RCCM) est contrôlé puis reçoit un badge ; sans pièces, il vend sans badge. Un vendeur peut avoir une équipe, avec les rôles existants (D48) limités à sa boutique. BurkiBuy peut vendre ses propres produits ; MON MOOD ne sera pas vendeur | Oui (avec accord) |
| B6 | Articles | Tous les articles de tous les vendeurs sont vérifiés par BurkiBuy avant publication. Tous types de produits (vêtements, électronique, électroménager, alimentaire, etc.) ; aucun produit interdit par BurkiBuy (voir point ouvert O1) | Oui (avec accord) |
| B7 | Commission | Pourcentage par vente, flexible. Calculée sur les articles après remise, hors livraison ; due une fois la commande remise et payée ; annulée si un retour est remboursé | Console (taux) |
| B8 | Encaissement | BurkiBuy encaisse les paiements mobiles, puis reverse aux vendeurs (voir point ouvert O2). Paiement à la réception gardé chez tous les vendeurs (D86) | Oui (avec accord) |
| B9 | Reversements | À la demande du vendeur (« retrait de fonds »). Montant minimum réglable. Frais de transfert payés par le vendeur. Une somme due par le vendeur (espèces reçues, retour après versement) est déduite du reversement suivant ; au-delà d'un plafond réglable, la boutique est suspendue | Console (minimum, plafond) |
| B10 | Livraison | Par le vendeur ou par les livreurs de BurkiBuy, selon la ville ou le vendeur ; BurkiBuy n'a pas encore de livreur. Un seul panier pour plusieurs vendeurs, avec une sous-commande et des frais de livraison par vendeur. Frais fixés par une grille BurkiBuy par ville. Retrait chez le vendeur possible s'il l'active | Console (grille) |
| B11 | Retours et litiges | 7 jours au minimum (D35) ; un vendeur peut offrir plus. Le vendeur répond sous 48 h ; sans réponse ou en cas de désaccord, BurkiBuy tranche. Le vendeur ne voit le numéro du client qu'après la commande ; le client écrit à BurkiBuy | Vendeur (délai plus long) |
| B12 | Codes promo et fidélité | Le vendeur paie ses codes promo, BurkiBuy les siens. Fidélité en pause au lancement (remplace l'ouverture prévue par D93) ; ensuite payée par les vendeurs et réglable depuis leur interface | Vendeur |
| B13 | Migrations | Les 90 migrations de MON MOOD sont gardées, sans fusion | Non |
| B14 | Dépôt | `kouratoussaint/burkibuy` reste public | Oui |

### Points ouverts

| # | Question | Bloque |
| --- | --- | --- |
| O1 | Produits interdits par la loi burkinabè ou par les règles de Google Play : les refuser malgré B6 ? | Publication sur Google Play |
| O2 | Encaissement pour le compte de tiers : confirmation d'un juriste ou de la BCEAO (instruction n° 001-01-2024 sur les services de paiement) | Premier paiement mobile réel |
| O3 | Moment où l'argent d'une vente devient disponible pour un retrait | Lot argent |
| O4 | Contrôle d'identité obligatoire ou non avant le premier retrait | Lot argent |
| O5 | Modification d'un article déjà en ligne : nouvelle vérification ou non | Lot V1 |
| O6 | Durée de conservation des pièces des vendeurs | Lot V1 |

## Corrections

- 25/12/2026 : point manquant après « BurkiBuy » rétabli (CGU, e-mails d'invitation et de mot de passe), perdu au
  renommage de « MON MOOD. » (B0).

## Suite

1. Brancher les services (DEMARRAGE_SERVICES.md), premier déploiement staging et premier APK.
2. Lot V1, vendeurs : maquettes de l'inscription, du badge et de la vérification des articles, préparées le 25/12/2026,
   **à valider** : https://claude.ai/artifact/3mZ9P2c7hNuhszjgxJMvpM
3. Lots place de marché : V1 vendeurs et droits par boutique, puis fiche article par type de produit, sous-commandes,
   argent, côté client, textes juridiques ; puis lancement.
