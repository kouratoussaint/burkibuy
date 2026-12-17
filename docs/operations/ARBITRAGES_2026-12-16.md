# Arbitrages de la nuit du 16/12/2026 (jalon 10, lots 10.1c à 10.9)

Consigne : « si y a une décision à prendre prends la meilleure ; si nécessaire avance avec des données de test que tu rendras modifiables en console ».

| # | Sujet | Décision | Modifiable |
| --- | --- | --- | --- |
| D31 | Package Android | `com.fasosoft.monmood` (demande). Ancien APK à désinstaller | — (définitif après publication) |
| D32 | Configuration Firebase | Valeurs publiques de `google-services.json` dans `firebase_options.dart`, faute de pouvoir créer un secret GitHub d'ici. Clé à restreindre au package dans Google Cloud | — |
| D33 | Envoi des notifications push | Fonction serveur `push-sender` (FCM HTTP v1) réveillée par la base. Inactive tant que le compte de service Firebase (secret) n'est pas fourni | docs/operations/NOTIFICATIONS_PUSH.md |
| D34 | Délais de livraison | 24 h Bobo-Dioulasso, 48 h ailleurs (fournis), par ville | Console, réglage `delivery.lead_hours` |
| D35 | Politique de retour (proposée) | 7 jours, non porté avec étiquettes, exclusions d'hygiène et articles personnalisés (sauf défaut), frais à la charge de la boutique si défaut, remboursement sous 7 jours, réponse sous 48 h ouvrées | CGU (texte), FAQ (console) |
| D36 | Durées de conservation | Captures de paiement et photos de retour : 12 mois ; journal des opérations : 3 ans ; journal des erreurs : 90 jours | Textes juridiques |
| D37 | Codes mobile money | Orange Money `*144*2#` (menu transfert, source publique de novembre 2026) ; Moov Money `*555#` (non confirmé) | Console « Paiement mobile » |
| D38 | Identité FasoSoft | Forme juridique et capital non fournis : absents des CGU plutôt qu'inventés | — |
| D39 | Recherche | Sur le catalogue gardé dans le téléphone (hors connexion, rapide), avec tolérance aux fautes ; pas d'extension serveur | — |
| D40 | Guide des tailles | Guide général d'exemple (S à XXL, mesures courantes) : à vérifier par la boutique | Console « Guides des tailles » |
| D41 | FAQ | 5 questions reprenant les décisions ci-dessus | Console « Questions fréquentes » |
| D42 | Suivi des plantages | Journal dans Supabase (`report_app_error`) au lieu de Crashlytics : sans son plugin Gradle, vérifiable seulement sur un téléphone, Crashlytics fait planter l'application au démarrage | — |
| D43 | Démarrage | Firebase démarre en parallèle de l'accueil | — |
| D44 | Hors périmètre de cette nuit | Photos dans les avis ; glisser-déposer des livraisons sur le Web ; mesures sur l'Itel (téléphone absent) | Lots ultérieurs |

## Corrections du 16/12/2026 (matin, demandées et validées)

| # | Sujet | Décision | Modifiable |
| --- | --- | --- | --- |
| D45 | Codes mobile money | Syntaxes fournies : Orange `*144*2*1*{numero}*{montant}#`, Moov `*555*2*1*{numero}*{montant}#`. Numéro (8 chiffres) et montant de la commande remplacés dans l'application ; le client appuie et le téléphone compose. Remplace D37 | Console « Paiement mobile » |
| D46 | Tarification | Masquée avec la personnalisation (`features.personalization`) : sans personnalisation, les prix se règlent sur l'article. Code gardé | Réglage `features.personalization` |
| D47 | Variantes | Bouton « Créer les tailles S à XXXXL » (Android et Web), couleur commune facultative, tailles déjà présentes ignorées, SKU automatique | — |
| D48 | Rôles | Administrateur, Gérant(e), Vendeur(se) (nouveau : commandes, stock, clients, encaissement), Caissier(ère), Livreur. Designer et Production désactivés (gardés pour l'historique, plus attribuables) ; leurs titulaires passent Vendeur(se) | Console « Équipe et rôles » |
| D49 | Console v3 | Maquettes ADM3 validées et intégrées sur Android : fiche commande, commandes, articles et catégories en tuiles, paiements, clients, menu Plus en tuiles. La console Web garde sa présentation | — |
| D50 | Logos Orange Money et Moov Money | Fichiers officiels fournis le 16/12/2026 (4 Orange, 3 Moov), gardés tels quels dans `docs/brand/logos-paiement`. Application et console : copies réduites à 256 px, sans retouche. Icône seule pour les pastilles et listes (flèches Orange sur noir, carré Moov orange) ; logo avec le nom pour les cartes de paiement et les réglages (carré noir Orange Money, carré bleu Moov Money Burkina Faso) | Remplacer les fichiers de `assets/payments` et `public/payments` |

## Écrans v4 et commande sans compte (16/12/2026, maquettes validées)

| # | Sujet | Décision | Modifiable |
| --- | --- | --- | --- |
| D51 | Commander sans compte | On visite sans session. La session invitée (connexion anonyme Supabase) ne naît qu'au premier « Ajouter au panier » ; aucun compte n'est créé sans demande. Coordonnées (nom, WhatsApp) et adresse demandées à la validation | Réglage Auth (déploiement) |
| D52 | Création du compte | Proposée sur « Commande reçue ». L'e-mail est relié à la session invitée (mêmes commandes), le mot de passe posé à la confirmation de l'e-mail ; s'il n'est plus connu (application relancée), il est redemandé | — |
| D53 | Retrouver une commande | Numéro de commande + WhatsApp ; la commande rejoint le téléphone. Seulement les commandes d'invités ; 5 essais par heure | — |
| D54 | Connexion depuis une session invitée | Rien n'est rattaché au compte (retour de la boutique après essai) : la commande reste une commande d'invité, retrouvable par numéro + WhatsApp. Reprise automatique supprimée (migration 20261216160000) | — |
| D55 | Réservés aux comptes | Avis, retours et échanges, favoris et alertes (choix de la boutique), bloqués aussi côté serveur | Migration |
| D56 | Invités dans la console | Un invité n'apparaît (clients, équipe) que s'il a commandé ; pastille « Invité » | — |
| D57 | Stock | Groupé par article ; « Ajouter » (entrée, journal « Réception ») ou « Fixer à » (inventaire) pour toutes les variantes, puis réglage par variante ; enregistrement en une seule opération | — |
| D58 | Fiche client | Profil calculé sur les commandes réelles non annulées : panier moyen, paiement préféré, tailles achetées, catégorie préférée ; « Fidèle » à partir de 2 commandes | — |
| D59 | Données propres à la personne | Panier, profil, adresses, commandes, favoris, alertes, notifications et permissions rechargés à chaque changement de personne (visiteur devenu invité, connexion, déconnexion) | — |
| D60 | Message au client au changement d'étape | Facultatif (200 caractères), obligatoire comme motif pour une correction, une annulation ou un refus. Affiché sous le statut, sous son étape dans la frise et dans la liste ; repris par la notification (« MM-000131 : message »). Messages rapides modifiables (réglage orders.quick_messages) | Console « Paramètres » |
| D61 | Captures dans la fiche commande | Les captures envoyées pour une commande s'affichent dans sa fiche (Android et web) avec l'image, le montant déclaré et l'état ; valider au montant constaté (reçu) ou refuser avec motif sans quitter la fiche. L'écran « Captures » reste la file de toutes les captures à vérifier | — |

## Console Web v3 (16/12/2026, maquettes W3 validées : « vas y integre »)

| # | Sujet | Décision | Modifiable |
| --- | --- | --- | --- |
| D62 | Console Web | Maquettes W3 (9 écrans, canevas de design) validées et intégrées : menu en 5 groupes avec compteurs (Captures et Paiements réunis sous « Paiements », Stock en entrée propre, Données de test rangées dans Paramètres), recherche globale Ctrl K, connexion en deux panneaux, commandes en liste + aperçu (onglets par étape, actions groupées Confirmer / Confier à un livreur, ↑ ↓ Entrée), fiche commande sur sa propre page (bandeau d'étapes, preuve de paiement, message au client, livraison), poste de vérification des captures (V / R), tableau de bord (À faire, commandé / encaissé, encaissé par moyen), stock groupé par produit (réglage groupé ou par variante), clients en liste + fiche, rôles en couleurs | — |
| D63 | Mot de passe oublié (console) | Lien Supabase vers `…/connexion?nouveau-mot-de-passe=1` ; l'adresse de la console est ajoutée aux adresses de retour autorisées à chaque déploiement (`ADMIN_WEB_URL`, défaut fasosoft.com) | Variable GitHub `ADMIN_WEB_URL` |
| D64 | Chemin public de la console | `/projets/monmood/admin/` par défaut au build (variable `ADMIN_WEB_BASE_PATH` ou option `base_path` pour un autre chemin) | Variable GitHub |

Non repris des maquettes (pas de données serveur pour les alimenter, rien inventé) : tuiles de catégories avec nombre d'articles, « Activité de l'équipe », référence de transaction à la validation d'une capture, impression groupée des bons de préparation.

## Exports et reçus PDF (16/12/2026, demande : « integre les export en Excel et en PDF tout ce qui est exportable »)

| # | Sujet | Décision | Modifiable |
| --- | --- | --- | --- |
| D65 | Exports | Excel (.xlsx, montants en nombres, en-tête figé) et PDF (logo, numéros de page, ligne de total) pour : commandes (onglet affiché), journal des encaissements, clients (toutes les pages), stock, articles, livraisons et rapport commandé / encaissé du tableau de bord (CSV gardé). Console Web : téléchargement ; console Android : feuille de partage du téléphone. Choix du formulaire : Web et Android | — |
| D66 | Reçu PDF | Chaque encaissement a un « Reçu PDF » (A5) : côté client (suivi de commande) et côté équipe (fiche commande, journal ; Web et Android). Contenu par `get_receipt` (client de la commande ou équipe) : logo, nom et WhatsApp de la boutique (choix du formulaire ; RCCM, IFU et adresse non fournis, absents), numéro, date, client, commande, moyen, référence, montant reçu, articles, total, payé et reste à la date du reçu ; « ANNULÉ » sur un encaissement annulé. Intégré sans maquette (choix du formulaire) | — |
| D67 | Logo des reçus | Version fond blanc reçue le 13/12/2026 à 22 h (`docs/brand/logo-fond-blanc.png`, copiée sans retouche), au lieu de la version transparente, sur les reçus PDF Web et Android (choix du porteur de projet). Le reste de l'application et les exports de listes gardent le logo transparent | Remplacer `logo-fond-blanc.png` et ses copies |

## Identité (16/12/2026, demande : « c'est nom et prénom, pas le contraire » ; « seul le numéro est obligatoire »)

| # | Sujet | Décision | Modifiable |
| --- | --- | --- | --- |
| D68 | Ordre de l'identité | « Nom Prénom » partout : toutes les fonctions serveur qui assemblent un nom (listes, fiches, reçus, rapports, console, livreur), l'application, la console Web et la console Android ; formulaires « Nom » puis « Prénom ». Exceptions gardées : avis publics (prénom + initiale du nom, protection de la vie privée), carte du livreur côté client (prénom seul) et salutation de la console Android (prénom) | — |
| D69 | Coordonnées d'un invité | Seul le numéro WhatsApp est obligatoire. Champ « Nom et prénom (facultatif) » : un seul mot passe (rangé dans le nom), plusieurs mots = nom puis prénom. Profil complet = WhatsApp + au moins une partie de l'identité. Compte : nom obligatoire, prénom facultatif | — |

## Session invitée (16/12/2026, retour : « compte créé » signalé, profil vide après connexion)

| # | Sujet | Décision | Modifiable |
| --- | --- | --- | --- |
| D70 | Session invitée sans bruit | La session invitée (D51) reste, mais n'est plus annoncée comme une inscription : la notification équipe « Nouveau client » part à l'inscription directe ou quand l'invité crée vraiment son compte (e-mail confirmé), plus à l'ouverture de la session. Après connexion à un vrai compte, l'application attend le profil de ce compte avant de juger s'il est complet ou de pré-remplir « Compléter mon profil » (corrige le profil vu vide). La suppression complète de la session invitée reste possible si un autre défaut apparaît | — |


## Statistiques v6 (16/12/2026, maquettes ST validées : « Validé »)

| # | Sujet | Décision | Modifiable |
| --- | --- | --- | --- |
| D71 | Statistiques | Nouvelle page « Statistiques » (Web : Pilotage › Statistiques ; Android : remplace l'ancien écran détaillé, même adresse) en trois onglets. **Ventes** : périodes (aujourd'hui, 7 j, 30 j, ce mois, cette année, dates au choix sur le Web) comparées à la période de même longueur juste avant ; encaissé, commandé, commandes, panier moyen, articles vendus, taux d'annulation, nouveaux clients, délai moyen de remise ; courbe commandé / encaissé par jour, semaine ou mois ; encaissé par moyen (logos officiels) et reste à encaisser ; catégories ; articles avec évolution ; livraison / retrait et quartiers ; clients nouveaux / fidèles / invités ; rapidité et qualité ; jours et heures forts. **Clients** : actifs, nouveaux, taux de réachat, valeur par client, avec compte / invités, nouveaux par semaine, habitudes, meilleurs clients, à relancer (plus de 60 jours sans commande, lien WhatsApp), reste à payer. **Rapport de la boutique** (semaine, mois, mois dernier, année) : titre, points forts et points à surveiller construits par règles fixes sur les chiffres (mêmes règles Web et Android, aucune interprétation libre), 8 chiffres clés, « en bref ». **Exports** : Excel à un onglet par partie, rapport PDF (2 pages avec graphique), CSV du détail des commandes (Web) ; Android : parties à cocher puis partage. Calculs serveur `admin_stats` (stats.read ou orders.read ; montants avec stats.finance, noms avec customers.read, stock avec stock.read) | Règles du rapport : `statsApi.ts` et `stats.dart` |

Définitions : client actif = au moins une commande non annulée sur la période ; nouveau client = première commande non annulée sur la période ; fidèle = 2 commandes non annulées ou plus à la fin de la période ; invité = session sans compte (D51). Le tableau de bord Web (« À faire ») est gardé à côté des statistiques.

## Article : stock et couleurs à la création (16/12/2026, demande : « pendant l'ajout d'un article on définisse la quantité (le stock) et les couleurs disponibles en même temps »)

| # | Sujet | Décision | Modifiable |
| --- | --- | --- | --- |
| D72 | Création d'un article | Le formulaire « Nouveau produit » (console Web et console Android) a une section « Tailles, couleurs et stock » : tailles à cocher (S à XXXXL) ou ajoutées à la main (ex. 38), couleurs nommées avec leur teinte, puis une quantité par combinaison taille × couleur (raccourci « Même quantité partout »). « Créer le produit » enregistre en une seule transaction serveur (`create_product_with_variants`) l'article en brouillon, une variante par combinaison et une réception de stock « Stock initial » journalisée pour chaque quantité ; si une ligne est refusée, rien n'est créé. Sans taille : une variante par couleur ; sans couleur : une par taille. La saisie des quantités demande la permission « Stock » (sinon elle est masquée et les variantes sont créées à 0). Sur un article existant, « Ajouter tailles et couleurs » (`add_variants`) remplace « Créer les tailles S à XXXXL » : mêmes champs, combinaisons déjà présentes ignorées. Les photos s'ajoutent toujours après la création | **Remplacée par D73** |

## Stock global par article (16/12/2026, demande : « On ne gère que la couleur et le stock du produit pas des variantes. Un produit a un stock global, des couleurs et des tailles. Le client choisit une couleur et une taille. » ; maquettes SG validées : « Intègre »)

| # | Sujet | Décision | Modifiable |
| --- | --- | --- | --- |
| D73 | Stock, couleurs et tailles | Un article a **un seul stock** (table `product_stock` : en stock, réservé, seuil d'alerte), une liste de couleurs (nom + teinte) et une liste de tailles. Le client choisit toujours une couleur et une taille ; chaque commande retire sa quantité du stock de l'article, quelle que soit la combinaison. Les combinaisons couleur × taille restent tenues par le serveur, invisibles en console, pour le panier, les commandes, les reçus et les retours (`set_product_options` les crée, renomme, réactive ou archive). **Prix par taille** conservé (vide = prix de l'article). **Photos par couleur** conservées : chaque photo est rattachée à une couleur ou à « Toutes couleurs » (`set_media_color`) ; la boutique montre les photos de la couleur choisie pour toutes ses tailles. **Reprise** : le stock de chaque article existant a été remis à une valeur aléatoire entre 12 et 34 (décision du 16/12), journalisée comme ajustement ; le réservé est conservé. Fiche article (Web SG-W-Article, Android SG-M-Article) : Stock (réception, inventaire, seuil, historique ; à la création « Stock de départ » et seuil, permission « Stock »), Couleurs, Tailles, Prix par taille ; création en une transaction (`create_product_full`). Page Stock (SG-W-Stock, SG-M-Stock) : une ligne par article. Alertes de stock bas (tableau de bord, statistiques, accueil console) comptées par article. Les anciennes APK appelant le stock par variante ne fonctionnent plus pour le stock : installer la nouvelle APK | Oui (avec accord) |

## Fiche article et accueil, lot F1 (16/12/2026 à 23:45, maquettes FP validées : « Les maquettes sont bonnes »)

| # | Sujet | Décision | Modifiable |
| --- | --- | --- | --- |
| D74 | Fiche et accueil | Cartes : plus de cœur (gardé seulement sur la page Favoris, pour retirer un article) ; remise sur la ligne du nom, juste avant. Fiche : cœur en bas à droite de la photo, compteur à gauche ; « N vendus » sous le nom ; pastilles de couleur gardées ; taille indisponible grisée, sans rayure, avec « XL et XXL indisponibles en Noir » ; quantité plafonnée au stock disponible (« Plus que N en stock : vous avez atteint la quantité disponible ») ; article épuisé : « Me prévenir du retour ». Le serveur refuse aussi au panier et à la commande une quantité au-delà du stock disponible ou du maximum par article. Remise affichée en montant (« −1 000 F ») par défaut, ou en pourcentage | Console › Paramètres › Boutique en ligne (Web et Android) : remise montant / %, seuil « N vendus » (10) et emplacements, message de partage, lien de l'application, limite au stock, maximum par article (0 = sans maximum), « Plus que N en stock » |
| D75 | Lien du partage | Demande : « c'est le lien de l'application ». Le partage envoie la photo de la couleur choisie, le message et le lien de l'application sur le Play Store (`com.fasosoft.monmood`). Ce lien fonctionnera après la publication (lot 9.5) ; d'ici là il peut être remplacé, ou vidé (message sans lien). Pas de page web d'article | Console › Paramètres › Boutique en ligne |
| D76 | Manques de la console | Demande : « Décide pour les manques de la console ». Ordre retenu (analyse `ANALYSE_CONSOLE_2026-12-16.md`) : F2 (réglages figés et écrans manquants), F3 (texte enrichi), puis C1 créer une commande pour un client et C2 modifier une commande, C3 remises groupées et codes promo, C4 remises de caisse des livreurs, C6 actions groupées sur les articles, C7 journal des opérations, C5 annonces aux clients ; la priorité 2 ensuite. Chaque lot passe par ses maquettes (D22) | Ordre ajustable sur demande |

## Réglages modifiables, lot F2 (17/12/2026 à 00:25, maquettes F2 validées : « Vas-y »)

| # | Sujet | Décision | Modifiable |
| --- | --- | --- | --- |
| D77 | Réglages de la console | Console Web › Paramètres en 6 onglets ; console Android › Paramètres en 6 sections (mêmes réglages). **Commandes et livraison** : délais de livraison par ville et des autres villes (jusqu'ici sans écran), retours (acceptés ou non, délai en jours, conditions), remise, frais, annulation, numéro. **Boutique en ligne** : lot F1. **Paiements** : Orange Money et Moov Money (proposé, numéro, titulaire, code avec aperçu ; Android : écran existant), envoi des captures (désactivé : bouton masqué et envoi refusé par le serveur). **Textes et messages** : messages rapides (jusqu'ici sans écran), FAQ, garanties de l'accueil (icône, texte, affichée), textes rassurants de la fiche ; {jours_retour} reprend le délai de retour. **Catalogue et clients** : tailles proposées (fiche article de la console), teintes proposées, seuils « Fidèle » (2 commandes) et « À relancer » (60 jours), seuils du rapport (10 %). **Identité** : nom, téléphone, adresse, ville, RCCM, IFU, mention des reçus, WhatsApp sur les reçus ; un champ vide est absent du reçu. Catalogue › Guides des tailles arrive sur la console Web. Le serveur applique : délai et ouverture des retours, captures, fidélité, relance, en-tête des reçus. Valeurs de départ : celles qui étaient écrites dans le code. Interrupteur des espèces à la réception (montré sur la maquette) : non fait, voir D86 | Console › Paramètres (Web et Android) |

## Lots F3 et C1 à C7 (17/12/2026, nuit, demande : « Continue F3 et fait C1 à C7 dans leur ordre avant livrer l'apk je m'en vais dormir »)

Travail fait sans maquettes validées (l'utilisateur dormait) : écrans composés avec les composants déjà validés (console v3 Web, tuiles Android), sans nouvelle identité visuelle. Les écrans restent à valider ; tout retour sera intégré.

| # | Sujet | Décision | Modifiable |
| --- | --- | --- | --- |
| D78 | Texte enrichi (F3) | Les grands textes acceptent : **gras**, *italique*, ++souligné++, listes à puces ou numérotées, intertitre (###), lien [texte](https://…). Barre d'outils avec aperçu (Web : Ctrl B, Ctrl I). Rendu sans HTML (rien d'exécuté). Appliqué à : description d'article, réponses de la FAQ, sous-titre des bannières. Non appliqué : description de catégorie (pas affichée aux clients), message au client (200 caractères), modèles de notification, textes légaux | Liste des champs sur demande |
| D79 | Commande saisie par l'équipe (C1) | Commandes › « + Nouvelle commande » (Web et Android, permission « Gérer les commandes ») : WhatsApp du client (8 chiffres ou +226…) ; client connu retrouvé par son numéro, sinon nom et prénom → fiche client sans compte (comme un invité, retrouve sa commande par numéro + WhatsApp). Articles (couleur, taille, quantité) au prix calculé par le serveur, stock contrôlé ; retrait ou livraison (ville, quartier, repère, frais proposés selon la ville et modifiables) ; canal (WhatsApp, téléphone, en boutique) ; confirmée tout de suite (par défaut) ; paiement déjà reçu (permission « Encaisser »). La fiche commande indique « Saisie par la boutique (canal) · membre » | Oui |
| D80 | Modifier une commande (C2) | Possible jusqu'à « Confirmée » incluse (avant « En préparation », quand le stock n'est pas encore sorti) ; pas pour un article personnalisé. Articles et quantités, frais de livraison, remise en FCFA, motif visible par le client. Totaux recalculés par le serveur ; si la commande est confirmée, sa réservation de stock suit les nouvelles quantités. Client prévenu (« Commande modifiée », nouveau total) ; étape du suivi « Commande modifiée (…) » ; journal d'audit avec l'avant/après. Un trop-payé éventuel reste visible dans le reste à payer | Étape limite sur demande |
| D81 | Promotions et codes (C3) | **Promotion groupée** (Boutique › Promotions et codes, permission « Catalogue ») : pourcentage (1 à 90) ou montant, sur des articles cochés ou une catégorie, dates facultatives ; elle écrit le prix promotionnel des articles (prix barré existant), prix par taille compris, arrondi aux 5 FCFA inférieurs ; un article dont le prix ne permet pas la réduction est ignoré et signalé ; « Terminer » remet les prix normaux. **Code promo** : 3 à 20 lettres/chiffres, pourcentage ou montant sur les articles (hors livraison), montant minimum, nombre total d'utilisations, une fois par client (par défaut), dates, actif ou non. Le client le saisit au récapitulatif de la commande (« Appliquer ») ; le serveur l'applique à la validation ; la commande et les reçus montrent « Remise (code …) ». 10 essais de code par heure et par client (contre les codes devinés). Une commande annulée libère son utilisation | Oui |
| D82 | Caisse et remises (C4) | Paiements › « Caisse et remises » (Web) et console Android › Caisse : espèces détenues par chaque membre = paiements « Espèces » qu'il a reçus − remises enregistrées (le mobile money n'est pas compté : il arrive sur les comptes de la boutique). Le gérant (« Annuler un paiement ») enregistre une remise (au plus le montant détenu), l'annule avec un motif, voit la clôture du jour par membre (espèces, mobile, remis, détenu) avec export ; chaque membre voit son seul solde | Oui |
| D83 | Annonces aux clients (C5) | Notifications › « Annonces aux clients » (permission « Notifications ») : titre, message (300 caractères), public : tous les clients, clients fidèles (seuil D77), clients ayant mis un article en favori (la notification ouvre l'article). Envoi comme notification « Promotions » : les clients qui les ont coupées ne la reçoivent pas ; équipe et invités exclus. Au plus 2 annonces sur 7 jours (Paramètres › Catalogue et clients). Historique des envois | Limite dans Paramètres |
| D84 | Actions groupées (C6) | Liste des articles : cases à cocher (Web) ou appui long (Android), puis Publier, Brouillon, Archiver, Dupliquer, Changer de catégorie. Publier ignore les articles sans prix (signalés). Dupliquer crée un brouillon « Copie de … » avec les mêmes couleurs, tailles et prix, sans photos ni stock | Oui |
| D85 | Journal des opérations (C7) | Administration › « Journal des opérations » (Web et Android, permission « Journal ») : qui a fait quoi et quand, plus récent d'abord ; filtres domaine, membre (Web), dates (Web), recherche ; pour une modification, seuls les champs changés (avant → après) ; export (Web). Lecture seule | — |

Risque signalé : la fiche d'un nouveau client sans compte (D79) est créée directement dans les comptes Supabase par le serveur ; testé en local, à vérifier sur l'environnement de test à la première commande saisie pour un nouveau client.

## Paiement à la réception (17/12/2026 à 08:00, réponse : « Paiement à la réception ne pas couper l'interrupteur »)

| # | Sujet | Décision | Modifiable |
| --- | --- | --- | --- |
| D86 | Paiement à la réception | Le paiement à la réception (espèces au livreur ou en boutique) reste toujours proposé. Pas d'interrupteur pour le couper ni de règle « payer avant la préparation » : l'interrupteur de la maquette F2 est abandonné | Sur demande |

## Validation modifiable et e-mails à l'administrateur (17/12/2026, maquettes VC validées : « Parfait » ; réponses : Brevo, adresses choisies en console, toutes les actions avec choix en console)

| # | Sujet | Décision | Modifiable |
| --- | --- | --- | --- |
| D87 | Modifier sa commande avant de confirmer | Écran « Valider la commande » (maquettes VC-M-Validation, VC-M-Modifier, VC-M-Retire) : articles en tête, avec corbeille (message « … retiré de la commande » et « Annuler »), boutons − et + plafonnés au stock disponible et au maximum par article (« Plus que N en stock »), touche « Couleur · Taille ▾ » qui ouvre la feuille « Modifier l'article » (couleur, taille grisée si indisponible, quantité, nouveau prix de la ligne, « Enregistrer », « Retirer de la commande »), « Ajouter d'autres articles » qui ouvre la boutique. Chaque changement modifie le panier ; prix, promotions, code promo et total recalculés par le serveur. Commande vide : « Votre commande est vide », « Retour à la boutique », confirmation impossible. La même feuille sert dans le panier (on peut désormais y changer la couleur). L'étiquette des combinaisons devient « Couleur · Taille » | — |
| D88 | E-mails à l'administrateur | Chaque action est envoyée par e-mail (service Brevo) aux adresses réglées dans Paramètres › E-mails à l'administrateur (10 au plus) : nouvelle commande d'un client, commande saisie par l'équipe, commande modifiée, changement d'étape, annulation, paiement enregistré ou annulé, capture envoyée, remise d'espèces, nouveau client (compte créé), nouvel avis, demande de retour, code promo utilisé, stock bas ou épuisé. Toutes cochées par défaut, décochables une à une. L'e-mail donne le client, les articles, le mode de remise, la remise, le total et l'étape, avec un bouton vers la console. Une commande créée et confirmée d'un coup n'envoie que l'e-mail de création. Envoi par la fonction serveur `admin-mailer` (file d'attente, 5 essais) ; e-mail de test depuis la console. Activation : secret GitHub `BREVO_API_KEY` (clé API Brevo) puis déploiement ; adresse d'expédition validée dans Brevo, saisie dans la console. Sans clé ou sans adresse : rien ne part | Console › Paramètres (Web et Android) |

## E-mails modifiables et fidélité : réponses du 17/12/2026 (10:05) à la proposition `PROPOSITION_MAILS_FIDELITE_2026-12-17.md`

| # | Sujet | Décision | Modifiable |
| --- | --- | --- | --- |
| D89 | Utiliser les points | Système par défaut : **valeur fixe**, 1 point = 10 FCFA, en réduction sur un article jusqu'à 100 % de son prix. Le système par **paliers** reste disponible et se choisit dans la console. Non cumulable avec un code promo | Console › Paramètres › Fidélité |
| D90 | Gagner des points | 1 point par tranche de 1 000 FCFA d'articles payés + 5 points par commande terminée (« Livrée » ou « Retirée » et entièrement payée). Bonus toutes les N commandes : disponible, à 0 (inactif). Expiration 12 mois après le gain. Pas de rattrapage des commandes passées avant l'ouverture | Console › Paramètres › Fidélité |
| D91 | E-mails | Modèles modifiables pour les e-mails à l'administrateur (balises client, commande, paiement, boutique, action ; logo officiel). E-mails aux clients : oui, dans un lot à part après la fidélité | — |

## Modèles d'e-mails modifiables (ME2, 17/12/2026, maquettes ME-W-Modeles et ME-M-Email validées : « parfait je valide »)

| # | Sujet | Décision | Modifiable |
| --- | --- | --- | --- |
| D92 | Modèles d'e-mails à l'administrateur | Paramètres › E-mails à l'administrateur › **Modèles** (Web : onglet ; Android : « Modifier les modèles »), permission « Paramètres ». Pour chacune des 14 actions : objet (150 caractères) et texte (5 000, mise en forme D78 : gras, italique, souligné, listes, intertitre, lien https) avec des **balises** `{{famille.champ}}` insérées par « Insérer une information » (Client, Commande, Paiement, Avis, Retour, Stock, Caisse, Code promo, Boutique, Action ; seules les familles qui ont un sens pour l'action sont proposées). `{{commande.articles}}` devient le tableau des articles (article, couleur · taille, quantité, prix). Information absente : « — ». Balise inconnue ou sans rapport avec l'action : refusée à l'enregistrement avec un message clair. Badge « Modifié » / « Par défaut », « Revenir au texte d'origine » (texte d'avant ME2, objet précédé de `{{boutique.nom}} ·`). Interrupteur « Bouton Ouvrir dans la console » par modèle. **Pied de page commun** (balises Boutique seulement). Aperçu à côté (Web) ou dessous (Android) avec la dernière vraie commande, sinon un exemple ; c'est la même mise en page que l'e-mail envoyé (`supabase/functions/admin-mailer/render.ts`, partagé avec la console Web). « Envoyer ce modèle en test » (modèle enregistré, même si l'action est décochée). En tête de chaque e-mail : le **logo officiel** (`docs/brand/logo-email.png`, copie identique publiée par la console en `email/logo.png`) et « MON MOOD. ». Les valeurs insérées sont affichées telles quelles : un nom ou un avis client contenant `**` ou `[lien](…)` ne met rien en forme et ne crée pas de lien. Chaque modification de modèle va au journal des opérations | Console › Paramètres (Web et Android) |

Écart signalé : dans la console Web, les balises sont surlignées en orange clair dans le champ (comme la maquette), mais gardent la police du texte (la maquette les montre en police à chasse fixe) : un vrai champ de saisie ne peut pas changer de police au milieu du texte sans casser le curseur.
