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

## Règles de la place de marché (réponses du porteur de projet, 25/12/2026 à 00:53 et 01:25)

Règles validées ; ce qui est déjà codé est indiqué plus bas (lots livrés). « Console » = réglable par BurkiBuy dans la console.

| # | Sujet | Décision | Modifiable |
| --- | --- | --- | --- |
| B5 | Vendeurs | Inscription libre : la boutique s'ouvre sans validation préalable. Particuliers et entreprises. Un vendeur qui fournit ses pièces (pièce d'identité, ou IFU/RCCM) est contrôlé puis reçoit un badge ; sans pièces, il vend sans badge. Un vendeur peut avoir une équipe, avec les rôles existants (D48) limités à sa boutique. BurkiBuy peut vendre ses propres produits ; MON MOOD ne sera pas vendeur | Oui (avec accord) |
| B6 | Articles | **Modifiée le 25/12/2026 à 01:25** : BurkiBuy ne vérifie pas les articles ; ils sont en ligne dès que le vendeur les publie, modifications comprises. Tous types de produits (vêtements, électronique, électroménager, alimentaire, etc.), sauf ceux que la loi ou Google Play interdit (B15). Version d'origine (00:53) : tous les articles vérifiés avant publication | Oui (avec accord) |
| B7 | Commission | Pourcentage par vente : un taux général, et un taux propre possible par boutique (pas de taux par catégorie). Calculée sur les articles après remise, hors livraison ; due une fois la commande remise et payée ; annulée si un retour est remboursé | Console (taux) |
| B8 | Encaissement | BurkiBuy encaisse les paiements mobiles, puis reverse aux vendeurs (voir point ouvert O2). Paiement à la réception gardé chez tous les vendeurs (D86) | Oui (avec accord) |
| B9 | Reversements | À la demande du vendeur (« retrait de fonds »). Montant minimum réglable. Frais de transfert payés par le vendeur. Une somme due par le vendeur (espèces reçues, retour après versement) est déduite du reversement suivant ; au-delà d'un plafond réglable, la boutique est suspendue | Console (minimum, plafond) |
| B10 | Livraison | Par le vendeur ou par les livreurs de BurkiBuy, selon la ville ou le vendeur ; BurkiBuy n'a pas encore de livreur. Un seul panier pour plusieurs vendeurs, avec une sous-commande et des frais de livraison par vendeur. Frais fixés par une grille BurkiBuy par ville. Retrait chez le vendeur possible s'il l'active | Console (grille) |
| B11 | Retours et litiges | 7 jours au minimum (D35) ; un vendeur peut offrir plus. Le vendeur répond sous 48 h ; sans réponse ou en cas de désaccord, BurkiBuy tranche. Le vendeur ne voit le numéro du client qu'après la commande ; le client écrit à BurkiBuy | Vendeur (délai plus long) |
| B12 | Codes promo et fidélité | Le vendeur paie ses codes promo, BurkiBuy les siens. Fidélité en pause au lancement (remplace l'ouverture prévue par D93) ; ensuite payée par les vendeurs et réglable depuis leur interface | Vendeur |
| B13 | Migrations | Les 90 migrations de MON MOOD sont gardées, sans fusion | Non |
| B14 | Dépôt | `kouratoussaint/burkibuy` reste public | Oui |
| B15 | Produits interdits | Les produits interdits par la loi ou par Google Play sont refusés. Sans vérification préalable (B6), cela passe par les conditions des vendeurs, les signalements des clients et le retrait par BurkiBuy | Oui (avec accord) |
| B16 | Rôle « Vendeur(se) » | Le nom du rôle (D48) est gardé dans les équipes des boutiques | Non |
| B17 | Pièces des vendeurs | Gardées tant que la boutique est sur BurkiBuy, effacées à sa fermeture | Oui (avec accord) |
| B18 | Argent disponible | L'argent d'une vente peut être retiré après le délai de retour de la boutique (B11) | Oui (avec accord) |
| B19 | Premier retrait | Pièce d'identité obligatoire avant le premier retrait, même sans badge | Oui (avec accord) |

### Points ouverts

| # | Question | Bloque |
| --- | --- | --- |
| O2 | Encaissement pour le compte de tiers : confirmation d'un juriste ou de la BCEAO (instruction n° 001-01-2024 sur les services de paiement) | Premier paiement mobile réel |

O1 est réglé par B15, O3 par B18, O4 par B19, O5 par B6 et O6 par B17.

## Lots livrés

| Lot | Contenu |
| --- | --- |
| V1-A (25/12/2026) | **Base seulement, sans écran** (migration `20261225090000_boutiques.sql`, test `76_boutiques`). Boutiques ouvertes librement, une par compte, nom unique (« BurkiBuy » réservé) ; la boutique de BurkiBuy reçoit les articles existants. Équipe invitée par e-mail, acceptée par la personne ; rôles limités à la boutique (`private.has_shop_permission`), sans accès au fichier clients ; équipe, pièces et fermeture réservées au propriétaire. Badge : pièces dans un stockage privé, lisibles par le contrôle 10 minutes après une ouverture inscrite au journal. Signalements des clients (10 par jour), article retiré non republiable, boutique suspendue (articles hors ligne, remis en ligne à la réouverture). Commission : taux général non réglé au départ, taux propre par boutique, BurkiBuy sans commission. Fermeture (ou suppression du compte) : refusée s'il reste une commande en cours, pièces effacées. Trois permissions BurkiBuy, données au seul Administrateur : `shops.read`, `shops.manage`, `shops.verify` |

Reste à faire dans V1 : droits des vendeurs sur les articles, le stock et les photos (V1-B), puis les écrans une fois les
maquettes validées (V1-C Android, V1-D console Web).

## Corrections

- 25/12/2026 : point manquant après « BurkiBuy » rétabli (CGU, e-mails d'invitation et de mot de passe), perdu au
  renommage de « MON MOOD. » (B0).

## Suite

1. Brancher les services (DEMARRAGE_SERVICES.md), premier déploiement staging et premier APK.
2. Lot V1, vendeurs : maquettes de l'inscription, du badge, de l'équipe et des signalements, mises à jour le 25/12/2026,
   **à valider** : https://claude.ai/artifact/3mZ9P2c7hNuhszjgxJMvpM
3. Lots place de marché : V1 vendeurs et droits par boutique, puis fiche article par type de produit, sous-commandes,
   argent, côté client, textes juridiques ; puis lancement.
