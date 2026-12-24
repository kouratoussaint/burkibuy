# Jalon 10 — Standards internationaux : plan d'intégration

Date : 15/12/2026 · Origine : retour utilisateur « UX 4/10, UI 6/10 », audit `AUDIT_UX_2026-12-15.md`.
Maquettes validées : https://claude.ai/artifact/3CV1oZ6UYyhakfkVTANcRr

## Décisions

| # | Question | Réponse |
| --- | --- | --- |
| D22 | Méthode | Maquettes v2 d'abord, validées avant tout code |
| D23 | Références | AliExpress et Jumia |
| D24 | Priorités | Notifications et suivi ; recherche et accueil ; finition et fiche article (le paiement en ligne intégré n'est pas prioritaire) |
| D25 | Paiement mobile | Pour chaque moyen, le numéro marchand et un code court USSD cliquable (Orange Money, Moov Money), réglés par la boutique ; pas d'intégration d'un compte marchand |
| D26 | Preuve de paiement | Le client envoie une **capture de la transaction** (prendre une photo ou choisir une image) ; l'équipe la valide (encaissement et reçu) ou la refuse avec un motif |
| D27 | Maquettes de l'application | Approuvées (« j'aime bien le nouveau design ») |
| D28 | Console | Priorité à l'application : la console Android de l'équipe passe avant la console Web |
| D29 | Ouverture de la console (15/12, 22:52) | Validée : chaque rôle arrive sur son écran utile. Livreur → Mes livraisons ; caissier → captures à vérifier ; manager et super administrateur → Accueil |
| D30 | Maquettes de la console (15/12, 22:52) | Validées (Web et Android) ; plan d'intégration demandé avant la suite |

## Principes d'intégration

1. **Fondations d'abord.** Les jetons de design et les composants v2 sont faits une fois, testés une fois, puis utilisés par tous les écrans, client comme équipe. Cela évite que chaque écran réinvente ses cartes, ses prix et ses états.
2. **Un lot = une livraison utilisable** : fusion, déploiement sur staging, APK, captures avant/après comparées aux maquettes. Aucun écran à moitié migré n'est livré : un écran passe en v2 entièrement ou pas du tout.
3. **Chaque fonction client arrive avec son pendant équipe sur Android.** Par exemple, la capture de paiement est livrée avec l'écran qui permet de la vérifier.
4. **Contrôles de qualité à chaque lot** :
   - tests golden des écrans à 360 dp et en caractères agrandis (130 %), sans texte tronqué ;
   - libellés TalkBack sur chaque action ;
   - tests pgTAP pour toute règle serveur ;
   - CI verte et audit de sécurité (test 29) à jour.
5. **Rien d'inventé.** Numéros, codes, délais de livraison et textes métier sont des réglages remplis par la boutique. Tant qu'un réglage est vide, l'élément qui en dépend est masqué, pas simulé.

## Lots, dans l'ordre

Taille indicative : S (1 livraison), M (2), L (3 ou plus).

| Lot | Contenu | Côté serveur | Dépend de | Taille |
| --- | --- | --- | --- | --- |
| **10.1 Fondations v2** | Jetons v2 (couleur remise, vert texte, rayons, ombres, typographie), composants : prix (jamais tronqué), carte article à hauteur fixe (note, ventes, livraison), pastilles de statut, filtres, feuille modale, squelettes, états vides et erreurs, barre d'actions, compte à rebours, galerie avec zoom. Coques de navigation : client (Accueil · Catégories · Panier · Commandes · Compte) et console Android (Accueil · Commandes · Livraisons · Articles · Plus), avec ouverture par rôle (D29). Les listes existantes passent aux nouvelles cartes | Aucun | — | L |
| **10.2 Suivi et notifications** | Suivi de commande v2 (bandeau d'arrivée, frise datée, carte livreur, paiement, reçu PDF, racheter) ; centre de notifications par catégorie ; préférences ; push prêt à brancher ; option WhatsApp mémorisée | Préférences de notification ; envoi push par le serveur (Firebase) ; heure de passage prévue | Fichier Firebase et compte de service (push) ; fournisseur WhatsApp (envois WhatsApp, plus tard) | M |
| **10.3 Recherche et accueil** | Recherche plein écran (suggestions, récentes, tendances, tolérance aux fautes), résultats et feuille de filtres, tri, défilement infini ; accueil v2 (adresse de livraison, bannières, garanties, catégories illustrées, ventes flash, vus récemment, recommandé). Côté équipe Android : « Accueil de la boutique » (bannières et sections) | Recherche tolérante (extensions pg_trgm et unaccent) avec filtres et pagination ; tendances anonymes ; tables des bannières et des sections, avec leur stockage | — | L |
| **10.4 Fiche article** | Galerie avec miniatures et zoom, couleurs nommées, guide des tailles, stock restant, « me prévenir du retour », date de livraison estimée, paiement, retours et protection, avis avec photos et filtres, similaires, partage, barre d'achat | Guides des tailles ; délais de livraison par ville (réglages) ; alertes de retour en stock ; articles similaires ; photos dans les avis | Délais de livraison par ville (boutique) | L |
| **10.5 Paiement mobile par capture** | Écran « Commande reçue » : cartes Orange Money et Moov Money avec code cliquable, capture par photo ou galerie ; « Payer le reste » dans le suivi. Côté équipe Android : vérification plein écran (valider ou refuser) ; réglages du paiement mobile | Réglages (numéros, codes avec {montant}) ; bucket privé des captures ; table des preuves (en attente, validée, refusée) ; validation reliée à l'encaissement existant ; notifications | Numéros et codes Orange Money et Moov Money | M |
| **10.6 Console Android de l'équipe** | Accueil (montants, à traiter), commandes (onglets, confirmer en glissant), fiche commande, livraisons (confier depuis une feuille), tournée du livreur, articles et éditeur (photo prise sur le téléphone, variantes et stock), stock (réception, inventaire), menu Plus selon le rôle | Compteurs « à traiter » ; ordre de tournée enregistré | — | L |
| **10.7 Compte v2** | Commandes par étape (à payer, en livraison, à noter…), favoris avec alerte de baisse de prix, centre d'aide et FAQ, retours et réclamations | Alertes de prix ; demandes de retour (traitées dans la console) ; FAQ en réglage | Politique de retour confirmée | M |
| **10.8 Console Web v2** | Les 8 écrans Web : tableau de bord, commandes avec actions groupées, fiche commande, paiements à vérifier, livraisons par glisser-déposer, articles, éditeur, accueil et bannières | Réutilise les fonctions des lots précédents | 10.3 à 10.6 | L |
| **10.9 Performance et pilotage** | Mesures sur l'Itel (démarrage, défilement), vignettes générées à l'envoi des photos, suivi des plantages, réglages après mesure | — | Itel ; Firebase (Crashlytics) | M |

L'ordre suit vos priorités (D24) : suivi et notifications, puis recherche et accueil, puis fiche article. Le lot 10.1 vient avant tout, car il donne à tous ces écrans leurs composants. Il corrige déjà, partout, les prix tronqués et les cartes inégales.

## Points à trancher (une proposition par défaut est indiquée)

| # | Question | Proposition |
| --- | --- | --- |
| Q1 | Le client voit-il le téléphone du livreur (carte livreur du suivi) ? | Oui : prénom et bouton d'appel ou WhatsApp, seulement pendant « En livraison » |
| Q2 | Afficher le nombre de ventes sur les cartes (« 120 vendus ») ? | Oui, à partir de 10 ventes |
| Q3 | « Mes coupons » (compte) et les coupons au panier ? | Masqués dans ce jalon ; lot dédié plus tard |
| Q4 | Distances et ordre de tournée calculés (« 2,1 km ») ? | Pas dans ce jalon : ordre réglé par le livreur ; la position GPS de l'adresse viendra plus tard |

## Ce qu'il faut fournir, et quand

| Élément | Pour le lot |
| --- | --- |
| Fichier Firebase (`google-services.json`) et compte de service | 10.2 (push) et 10.9 (plantages) |
| Délais de livraison par ville | 10.4 |
| Numéros marchands et codes courts Orange Money et Moov Money | 10.5 |
| Politique de retour confirmée (7 jours proposés) | 10.7 |
| Fournisseur WhatsApp Business | Envois WhatsApp, quand il sera choisi |
| Téléphone Itel pour les mesures | 10.9 |

## Risques et parades

| Risque | Parade |
| --- | --- |
| Pendant la migration, des écrans v1 et v2 cohabitent | 10.1 fait d'abord les coques et les cartes, qui sont présentes partout ; ensuite, un écran migre entièrement en un lot |
| Composer un code USSD contenant « # » depuis l'application varie selon les téléphones | Lien `tel:` encodé, testé sur l'Itel et le S22 ; bouton « Copier le code » en secours |
| Le push dépend de Firebase | Écrans et préférences livrés avant ; l'envoi s'active dès réception du fichier, sans nouvelle maquette |
| Volume de travail | Lots livrables un par un : vous pouvez réordonner ou arrêter entre deux lots |

## Avancement

| Étape | État | Contenu livré |
|---|---|---|
| 10.1a Jetons, composants, cartes et prix | Livré le 16/12/2026 | Jetons v2 (`discount` #C2410C, `successInk` #047857, `rating`, `scrim`). Composants `mm_v2.dart` : prix v2 (montant jamais coupé, ancien prix et remise dessous), ligne note et ventes, pastille de statut, squelette, état vide, section. Carte article v2 à hauteur fixe calculée avec la taille de texte du téléphone, squelette de carte, grille à cartes égales (boutique, accueil, favoris, similaires) ; petite carte des ventes flash au prix v2. Serveur : `product_sales_counts()` (pièces des commandes non annulées, articles publics, affiché à partir de 10, Q2). La mention de livraison des cartes attend les délais par ville (10.4) |
| 10.1b Navigation client et console, ouverture par rôle | Livré le 16/12/2026 | Barre du bas v2 commune (`MmBottomNav`). Client : Accueil · Catégories · Panier · Commandes · Compte (« Créer » si la personnalisation est active). Console Android (`/admin`) : Accueil · Commandes · Livraisons · Articles · Plus, onglets selon les permissions ; menu « Plus » groupé (Ventes, Catalogue, Boutique en ligne, Administration), filtré par rôle, avec « Retour à la boutique ». Ouverture (D29) : livreur → Livraisons ; caissier → Paiements (captures au lot 10.5) ; manager et super administrateur → Accueil. Retour : onglet d'ouverture, puis boutique. Les écrans des onglets restent ceux de la v1 jusqu'au lot 10.6 |
| 10.1c États de chargement, vides et d'erreur ; finition des listes | Livré le 16/12/2026 | `MmErrorState` (hors connexion ou erreur, « Réessayer »), `MmListSkeleton`, `ProductGridSkeleton` (cartes squelettes de même taille). Appliqués : accueil, boutique, panier (vide avec « Découvrir la boutique »), commandes, suivi, notifications, fiche indisponible, adresses ; listes de la console (clients, articles, stock, avis, notifications, tableau de bord) |
| 10.2 Suivi et notifications | Livré le 16/12/2026 | Suivi v2 : bandeau d'arrivée (date de la boutique, sinon délai de la ville : 24 h Bobo-Dioulasso, 48 h ailleurs, réglables), frise verticale datée, carte du livreur (prénom, appel, WhatsApp) seulement « En livraison » (Q1), vignettes des articles, « Racheter ». Centre de notifications : Toutes, Commandes, Promotions, Compte ; préférences (catégories, push, WhatsApp mémorisé). Push : Firebase dans l'application (jeton enregistré, ouverture de l'écran lié) ; expéditeur serveur `push-sender` (FCM HTTP v1) prêt, activé avec le compte de service (docs/operations/NOTIFICATIONS_PUSH.md). Réglages génériques de la boutique (`private.setting_specs`) |
| 10.3 Recherche et accueil | Livré le 16/12/2026 | Recherche plein écran : récentes (téléphone, effaçables), tendances anonymes (≥ 3 recherches en 7 jours ; numéros et e-mails ignorés), catégories, suggestions pendant la saisie. Recherche tolérante aux fautes (distance d'édition, inversions), classement par pertinence (nom > catégorie > description), tri « Les plus vendus », filtre de prix, pastille du nombre de filtres. Accueil v2 : « Livrer à <ville> », bannières de l'équipe (défilement auto), garanties (paiement à la livraison, retour 7 jours, livré en 24 à 48 h), catégories illustrées, vus récemment. Console : « Accueil et bannières » (création, image, lien, fin, ordre, activation). Choix : recherche sur le catalogue gardé dans le téléphone (rapide, hors connexion), pas d'extension serveur |
| 10.4 Fiche article | Livré le 16/12/2026 | Galerie : miniatures, plein écran avec zoom (pincer, double appui). Guide des tailles (article > catégorie > général ; guide général d'exemple modifiable dans la console « Guides des tailles »). « Plus que N en stock » (5 ou moins). « Me prévenir du retour » (alerte notifiée une fois). Livraison estimée selon la ville de l'adresse par défaut (Bobo 24 h, autres 48 h). Paiement, retour sous 7 jours, achat protégé (lien vers les CGU). Filtre des avis par note. « Vous aimerez aussi ». Partage WhatsApp. Serveur : size_guides, product_low_stock, product_alerts (stock et prix, notifiées par modèles « alert.* »). Photos dans les avis : non faites (lot ultérieur) |
| 10.5 Paiement par capture | Livré le 16/12/2026 | Réglages : Orange Money +226 67 40 20 44 et Moov Money +226 71 22 22 28 (titulaire KOURA Toussaint), codes à composer *144*2# et *555# (à vérifier ; console « Paiement mobile »). Client : après la commande et dans le suivi, cartes par moyen (numéro à copier, code cliquable, étapes), envoi de la capture (photo ou galerie, montant), liste des captures et de leur état. Équipe : « Captures de paiement » (capture en grand, valider au montant constaté → encaissement et reçu ; refuser avec motif → client prévenu) ; le caissier ouvre la console sur cet écran (D29). Serveur : bucket privé payment-proofs, payment_proofs (journalisée), submit/review/pending, notifications ; captures effacées 12 mois après vérification ou à la suppression du compte |
| 10.6 Console Android | Livré le 16/12/2026 | Accueil de la console : montants du jour (encaissé, ventes, commandes), tuiles « À traiter » selon le rôle (à confirmer, à préparer, prêtes, sans livreur, mes livraisons, captures, stock bas) qui ouvrent la liste filtrée, dernières commandes ; tableau de bord détaillé accessible. Pastilles sur la barre (commandes à confirmer, livraisons, captures dans Plus). Commandes : glisser vers la droite pour confirmer. Livreur : « Ordonner ma tournée » (glisser-déposer, ordre gardé sur le serveur, Q4). Serveur : console_overview, set_route_order, orders.route_position. Les écrans Articles, éditeur (photo prise sur le téléphone déjà possible) et Stock gardent leur présentation actuelle avec les états v2 |
| 10.7 Compte v2 | Livré le 16/12/2026 | Commandes par étape (Toutes, En cours, En livraison, À noter, Terminées, avec compteurs). Favoris : « Alerte de baisse de prix » (prix retenu à l'abonnement, notification à la baisse). Centre d'aide : FAQ réglable (5 questions de départ reprenant les décisions du 16/12), WhatsApp, conditions. Retours : demande depuis la commande (7 jours après réception, motif, échange ou remboursement, précisions, photo facultative), suivi de l'état ; console « Retours » (accepter avec consigne, refuser avec raison, clôturer) et « Questions fréquentes ». Serveur : return_requests (journalisée), bucket privé return-photos, notifications, photos effacées 12 mois après décision ou à la suppression du compte |
| 10.8 Console Web v2 | Livré le 16/12/2026 | Nouvelles pages : Captures de paiement (capture en grand, montant constaté, valider avec reçu, refuser avec motif), Retours (accepter, refuser avec raison, clôturer), Accueil et bannières (création, image, lien, ordre, affichage). Tableau de bord : bloc « À traiter » et encaissé du jour (mêmes compteurs que l'Android). Commandes : « Confirmer les N commandes reçues » en une action. Menu : 19 entrées. Non fait : glisser-déposer des livraisons sur le Web (la tournée se règle sur Android) |
| Corrections du 16/12 | Livré le 16/12/2026 | Aide et contact illustrés (bandeau, cartes WhatsApp, appel, e-mail, icônes de la FAQ) ; icônes des notifications et des textes juridiques. Codes mobile money avec numéro et montant (D45). Tarification masquée (D46). Tailles S à XXXXL en un appui (D47). Rôles boutique (D48). Console v3 sur Android (D49) : fiche commande (bandeau total, payé, reste et étapes datées ; client avec appel et WhatsApp ; articles avec vignettes ; historique en frise), liste des commandes (compteurs, couleur d'état, ville, vignettes, mode de paiement), paiements et clients avec chiffres clés, catégories en tuiles, prix barré et stock sur les articles, menu Plus en tuiles avec compteurs et rôle. Serveur : migrations 20261216100000 à 20261216130000 (`create_size_variants`, `roles.active`, `console_header`, `customer_kpis`, liste des commandes enrichie) |
| Écrans v4 et commande sans compte | Livré le 16/12/2026 | Console : stock groupé par article (toutes les variantes d'un coup ou une à une), fiche client (bandeau, actions, chiffres, profil calculé, adresses, avis), avis (statistiques, filtres, client et commande ouverts sous l'avis), équipe et rôles (compteurs, filtres, rôles en couleur, dernière connexion). Client : « Mes commandes » (bande d'état, vignettes, reste à payer, avancement, actions). Commande sans compte : session invitée, coordonnées et adresse à la validation, compte proposé après la commande, « Retrouver ma commande », reprise à la connexion, fonctions réservées verrouillées (D51 à D58). Serveur : migrations 20261216140000 et 20261216150000 |
| Console Web v3 | Livrée le 16/12/2026 | Maquettes W3 intégrées (D62 à D64) : coque, connexion, commandes, fiche commande, paiements, tableau de bord, stock, clients, rôles |
| Statistiques v6 | Livrée le 16/12/2026 | Maquettes ST validées (D71) : Ventes, Clients, Rapport de la boutique, exports Excel / PDF / CSV, Web et Android |
