# Jalon 7 — Boutique (façon AliExpress, vendeur unique) : plan

**Réorientation du 15/12/2026 (D20), précisée le même jour.** La priorité devient une boutique en ligne :
MON MOOD. publie ses articles (ex. ses T-shirts, avec leurs photos réelles) et les clients les commandent, comme sur
AliExpress mais avec **un seul vendeur**. L'aperçu 3D n'est plus prioritaire ; la création personnalisée vient après.
Ce jalon remplace, en priorité, le jalon 7 « Administration » du rapport de phase 1 (contrôle technique et revue
humaine, qui servaient aux créations des clients).

## Réponses du 15/12/2026

| Question | Réponse |
| --- | --- |
| Ce qu'on publie | **L'article lui-même** (le T-shirt et ses photos), pas un design séparé |
| Vendeurs | **MON MOOD. seul** |
| Prix | **Prix de l'article, avec un prix différent possible par variante** (taille, couleur), saisi par l'atelier |
| Fonctions « façon AliExpress » | **Prix barré / promotions, avis clients, nouveautés / meilleures ventes** |
| Création personnalisée | **Masquée pour l'instant**, code conservé |

## Réutilisé tel quel

Catalogue du jalon 3 (catégories, articles, variantes taille/couleur, photos par article et par couleur, stock par
variante, recherche, filtres, favoris, cache hors ligne), panier, tunnel de commande (livraison ou retrait, frais par
ville, aucune commande en double), suivi client, notifications, « Contacter » WhatsApp, admin Commandes, paiement à la
réception.

## Mis en pause (masqué, non supprimé)

Onglet « Créer », éditeur, bouton « Personnaliser », modèles et collections de modèles, aperçu 3D, demandes de
modification avec nouvelle version de création, règles de prix à la surface. Interrupteur unique :
réglage `features.personalization` (faux par défaut).

## Règles proposées

- **Prix** : prix de l'article ; une variante peut avoir son propre prix. Toujours en FCFA entiers.
- **Promotion** : prix barré (ancien prix) affiché avec le pourcentage de réduction ; dates de début et de fin
  facultatives ; sur l'article ou sur une variante.
- **Prix d'une commande** : prix des variantes (promotion comprise si elle est en cours) × quantités, plus la livraison
  de la ville ; calculé et figé par le serveur (`compute_quote`, `place_order` inchangés dans leur principe).
  Les remises par quantité de la grille ne s'appliquent pas aux articles de la boutique (non demandé).
- **Avis** : un avis par article commandé et **reçu** (livré ou retiré) ; note de 1 à 5 et commentaire facultatif ;
  l'atelier peut masquer un avis ; note moyenne et nombre d'avis sur les cartes et la fiche.
- **Nouveautés** : articles publiés le plus récemment. **Meilleures ventes** : quantités commandées sur 90 jours,
  commandes annulées exclues. **Promotions** : articles en promotion en cours.
- **Commande** : Reçue → **Confirmée par l'atelier** (stock réservé, S2) → En préparation → Prête / En livraison →
  Livrée / Retirée ; annulation selon M6. Aucune revue de création pour les articles de la boutique.

## Lots

| Lot | Contenu |
| --- | --- |
| 7.1 | Prix et promotions : prix de l'article et des variantes, prix barré et dates ; saisie dans l'admin Android et Web ; devis, panier et commande pour les articles de la boutique ; interrupteur `features.personalization` (Créer, Personnaliser, modèles et 3D masqués) |
| 7.2 | Boutique client façon AliExpress : accueil (promotions, nouveautés, meilleures ventes, catégories), cartes avec photo, prix, prix barré et réduction, note ; fiche article (photos par couleur, choix couleur et taille avec leur prix, quantité, Ajouter au panier, Commander) |
| 7.3 | Avis clients : avis après réception depuis le suivi de commande, affichage sur la fiche, moyenne ; modération dans l'admin Android et Web |
| 7.4 | Commande simplifiée : confirmation par l'atelier avec réservation du stock, statuts, libellés et notifications adaptés, admin Commandes |
| 7.5 | Clôture : rapport, démonstration « je publie un T-shirt en promotion, un client le commande, l'atelier confirme, le client laisse un avis » |

## Avancement

| Lot | État |
| --- | --- |
| Icône | Fait (15/12/2026) : symbole du logo officiel extrait sans retouche, fond blanc ; icône Android classique et adaptative, Google Play 512 px, favicon admin Web (`scripts/brand/generate_icons.py`) |
| 7.1 | Fait (15/12/2026) : prix de l'article et prix propre par variante, promotion (prix barré, dates), `private.variant_price` ; devis, panier et commande des articles de la boutique **sans grille** (la grille ne sert plus qu'aux frais de livraison et aux articles personnalisés) ; saisie dans l'admin Android et Web ; fiche article : prix, ancien prix barré, réduction, quantité, « Ajouter au panier » et « Commander » ; personnalisation masquée (onglet Créer, Mes créations, collections) par `features.personalization` ; 22 tests pgTAP |
| 7.2 | Fait (15/12/2026) : accueil façon AliExpress (Promotions, Nouveautés, Meilleures ventes sur 90 jours, Tous nos articles), cartes avec prix, ancien prix barré et pastille de réduction, Boutique avec tri (pertinence, nouveautés, prix croissant ou décroissant) et filtre « En promotion », articles sans prix masqués ; RPC publique `shop_best_sellers` (totaux par article, commandes annulées exclues) ; 5 tests pgTAP |
| 7.3 | Fait (15/12/2026) : avis clients (note de 1 à 5, commentaire facultatif de 1 000 caractères au plus) donné depuis le suivi d'une commande livrée, retirée ou clôturée, un avis par article commandé, modifiable ou retirable ; auteur affiché en prénom et initiale ; moyenne et nombre d'avis sur les cartes, moyenne, répartition et derniers avis sur la fiche ; modération (catalog.manage) dans l'admin Android et Web : masquage avec motif communiqué au client, remise en ligne, journalisée ; table `product_reviews` (RLS), RPC `submit_review`, `delete_my_review`, `product_reviews_list`, `product_rating_summaries`, `admin_list_reviews`, `set_review_visibility` ; 20 tests pgTAP |
| Nettoyage | Fait (15/12/2026, demandé : « enlève tous les éléments qui ne sont pas nécessaires ») : masqués tant que la personnalisation est en pause (code conservé, D20) : module admin Personnalisation (Android et Web), entrée « Crédits » des modèles 3D (profil), types de vue par face et mention des modèles 3D dans les photos d'article ; modules admin pas encore livrés (Tableau de bord, Production, Clients, Livraisons, Paiements, Statistiques, Fichiers de production, Paramètres) retirés des menus Android et Web ; l'admin Web s'ouvre sur le premier module disponible |
| Design | 3 propositions de refonte (A Marché, B Clair et efficace, C Galerie), 6 écrans chacune, sur un canevas de maquettes ; **A retenue** le 15/12/2026 (D21), appliquée par lots |
| Textes | Fait (15/12/2026, demandé) : présentation adaptée à la boutique ; « atelier » remplacé par « boutique » dans les textes vus par les clients et l'équipe (Android, admin Web, messages du serveur, modèles de notification ; migration `20261215220000_libelles_boutique.sql`) ; « rayon » remplacé par « boutique » dans les maquettes. Les écrans de personnalisation, masqués, gardent « atelier » (nom de l'éditeur) |
| Design A, lot 1 | Fait (15/12/2026) : barre du bas Accueil, Boutique, Panier (pastille du nombre d'articles), Commandes, Compte (le panier et les commandes ont chacun leur onglet) ; accueil : en-tête blanc (logo, favoris, notifications), recherche à bordure orange, raccourcis ronds (Promos, Nouveautés, catégories), bannière « Ventes flash » (plus forte réduction, compte à rebours si la promotion a une date de fin), sections Ventes flash, Nouveautés et Meilleures ventes sur cartes blanches, « Recommandé pour vous » ; cartes d'article redessinées ; jeton `surfaceMuted` #F3F4F6 (fond gris des écrans boutique) |
| Design A, lot 2 | Fait (15/12/2026) : Boutique avec recherche toujours visible (ouverte depuis l'accueil, curseur dans le champ), onglets de catégories, pastilles Trier / En promotion / Taille / Couleur, nombre d'articles ; fiche article avec photo pleine largeur et boutons ronds (retour, favori, panier avec nombre d'articles), bandeau « Vente flash » avec compte à rebours si la promotion est datée, prix en premier, couleurs et tailles, quantité, livraison / paiement / question WhatsApp à la boutique, description, avis, barre « Ajouter au panier » + « Commander » |
| 7.4 (serveur et libellés) | Fait (15/12/2026) : commande d'articles de la boutique : Reçue → **Confirmée par la boutique** (orders.manage) → **En préparation** (production.manage) → Prête au retrait ou En livraison (deliveries.manage) → Retirée ou Livrée ; sans contrôle technique ni revue humaine (réservés aux créations) ; stock : réservation à la confirmation (S2), alerte « Stock insuffisant » à l'équipe stock en cas de manque sans refuser la commande (S3), sortie du stock au passage « En préparation », réservation libérée à l'annulation ; messages client « Commande confirmée », « En préparation » ; frise client Reçue · Confirmée · En préparation · En livraison / Prête au retrait · Livrée / Retirée ; migration `20261215240000_parcours_boutique.sql`, 24 tests pgTAP. **Décisions du 15/12/2026** : préparation permise même sans stock suffisant (ce qui est en stock sort, le manque est libéré et l'équipe stock reçoit « Préparée sans stock suffisant ») ; une commande annulée après sa préparation est réintégrée automatiquement au stock (mouvement d'entrée journalisé) ; migration `20261215260000_stock_preparation.sql`, 27 tests pgTAP au total pour le lot |
| 7.4 (écrans client, design A) | Fait (15/12/2026) : panier (articles sur cartes blanches avec photo, variante, prix, quantité modifiable sur place, retrait ; économie des promotions ; total et « Commander (n) » fixés en bas ; onglet « Panier (n) ») ; validation (mode de remise en deux cartes, adresse, paiement à la réception, note, récapitulatif ; « À payer à la réception » et « Confirmer la commande » fixés en bas) ; suivi (statut en pastille, phrase d'explication, frise horizontale verte / orange / grise, bouton vert « Contacter la boutique ») |
| 7.5 | Fait (15/12/2026) : rapport de clôture et scénario de démonstration (`JALON_07_RAPPORT.md`) ; démonstration sur appareil à faire |

**Livraison** : tant qu'aucune grille n'est publiée avec des frais de livraison, seul le retrait est possible. Pour
livrer, publier une grille (Tarification) contenant au moins une règle « Livraison » ; ses autres règles ne
s'appliquent qu'aux articles personnalisés.

## Après

J8 (inchangé) : livraison, encaissement, statistiques. Plus tard : personnalisation (éditeur, revue humaine, 3D).

## Questions encore ouvertes

M6 (annulation), M8 (numéro de commande), lieu de retrait, fournisseurs de notifications. Logo et icône validés. La grille tarifaire d'essai ne sert plus qu'aux frais de livraison par ville.
