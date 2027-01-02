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
| B2 | Marque provisoire (B0) | Logo reçu le 24/12/2026, utilisé comme logo et, sans le texte, comme icône ; couleurs tirées du logo (vert `#306E35` principal, rouge, jaune, bleu) ; slogan « Achetez et vendez en toute sérénité. » (25/12/2026 à 03:12) | Oui : couleurs, slogan |
| B3 | Services non encore branchés (B0) | Aucun secret MON MOOD n'est repris. Tant que les services BurkiBuy ne sont pas créés : notifications push coupées dans l'application (Firebase vide), tâches planifiées inactives (variable de dépôt `SECRETS_READY`), pas de déploiement. Guide : [DEMARRAGE_SERVICES.md](DEMARRAGE_SERVICES.md) | — |
| B4 | Hérité de MON MOOD, à revoir pour la place de marché | Textes juridiques (édités par FasoSoft, rédigés pour une boutique unique) ; préfixe des numéros de commande `MM-` (réglable dans Paramètres) ; personnalisation des vêtements (en pause, D20) ; modèles 3D de démonstration | À décider |

## Règles de la place de marché (réponses du porteur de projet, 25/12/2026 à 00:53 et 01:25)

Règles validées ; ce qui est déjà codé est indiqué plus bas (lots livrés). « Console » = réglable par BurkiBuy dans la console.

| # | Sujet | Décision | Modifiable |
| --- | --- | --- | --- |
| B5 | Vendeurs | Inscription libre : la boutique s'ouvre sans validation préalable. Particuliers et entreprises. Un vendeur qui fournit ses pièces (pièce d'identité, ou IFU/RCCM) est contrôlé puis reçoit un badge ; sans pièces, il vend sans badge. **Précisé le 25/12/2026 à 02:01** : une seule boutique par compte ; une boutique n'a pas d'équipe, seul son propriétaire la tient (les équipes n'existent que pour BurkiBuy). BurkiBuy peut vendre ses propres produits ; MON MOOD ne sera pas vendeur | Oui (avec accord) |
| B6 | Articles | **Modifiée le 25/12/2026 à 01:25** : BurkiBuy ne vérifie pas les articles ; ils sont en ligne dès que le vendeur les publie, modifications comprises. Tous types de produits (vêtements, électronique, électroménager, alimentaire, etc.), sauf ceux que la loi ou Google Play interdit (B15). Version d'origine (00:53) : tous les articles vérifiés avant publication | Oui (avec accord) |
| B7 | Commission | Pourcentage par vente : un taux général, et un taux propre possible par boutique (pas de taux par catégorie). Calculée sur les articles après remise, hors livraison ; due une fois la commande remise et payée ; annulée si un retour est remboursé | Console (taux) |
| B8 | Encaissement | BurkiBuy encaisse les paiements mobiles, puis reverse aux vendeurs (voir point ouvert O2). Paiement à la réception gardé chez tous les vendeurs (D86) | Oui (avec accord) |
| B9 | Reversements | À la demande du vendeur (« retrait de fonds »). Montant minimum réglable. Frais de transfert payés par le vendeur. Une somme due par le vendeur (espèces reçues, retour après versement) est déduite du reversement suivant ; au-delà d'un plafond réglable, la boutique est suspendue | Console (minimum, plafond) |
| B10 | Livraison | Par le vendeur ou par les livreurs de BurkiBuy, selon la ville ou le vendeur ; BurkiBuy n'a pas encore de livreur. Un seul panier pour plusieurs vendeurs, avec une sous-commande et des frais de livraison par vendeur. Frais fixés par une grille BurkiBuy par ville. Retrait chez le vendeur possible s'il l'active | Console (grille) |
| B11 | Retours et litiges | 7 jours au minimum (D35 ; ramené à 1 jour par B79) ; un vendeur peut offrir plus. Le vendeur répond sous 48 h ; sans réponse ou en cas de désaccord, BurkiBuy tranche. Le vendeur ne voit le numéro du client qu'après la commande ; le client écrit à BurkiBuy | Vendeur (délai plus long) |
| B12 | Codes promo et fidélité | Le vendeur paie ses codes promo, BurkiBuy les siens. Fidélité en pause au lancement (remplace l'ouverture prévue par D93) ; ensuite payée par les vendeurs et réglable depuis leur interface | Vendeur |
| B13 | Migrations | Les 90 migrations de MON MOOD sont gardées, sans fusion | Non |
| B14 | Dépôt | `kouratoussaint/burkibuy` reste public | Oui |
| B15 | Produits interdits | Les produits interdits par la loi ou par Google Play sont refusés. Sans vérification préalable (B6), cela passe par les conditions des vendeurs, les signalements des clients et le retrait par BurkiBuy | Oui (avec accord) |
| B16 | Rôle « Vendeur(se) » | Le nom du rôle (D48) est gardé dans l'équipe de BurkiBuy | Non |
| B17 | Pièces des vendeurs | Gardées tant que la boutique est sur BurkiBuy, effacées à sa fermeture | Oui (avec accord) |
| B18 | Argent disponible | L'argent d'une vente peut être retiré après le délai de retour de la boutique (B11) | Oui (avec accord) |
| B19 | Premier retrait | Pièce d'identité obligatoire avant le premier retrait, même sans badge | Oui (avec accord) |
| B20 | Équipe et droits de BurkiBuy | Une personne rejoint l'équipe sur invitation par e-mail, qu'elle accepte. Les droits de la place de marché (voir, suspendre et retirer, pièces et badge, commission) sont séparés et peuvent être donnés à n'importe quel rôle ; d'autres rôles peuvent être créés | Console |
| B21 | Options | Le plus possible d'options de l'application restent réglables depuis la console. Tout nouveau lot place ses limites et interrupteurs dans Paramètres | Console |
| B22 | Site Web | BurkiBuy est aussi un site Web pour les clients et les vendeurs, léger, dans le même projet que la console (réponses du 25/12/2026 à 02:57). Adresse : `burkibuy.com/app` | Oui (avec accord) |
| B23 | Connexion unique | Une seule page de connexion pour tous. Elle ouvre l'espace du profil : site (client), Ma boutique (vendeur), console (équipe). Un compte à plusieurs profils retrouve son dernier espace utilisé et change d'espace par un bouton. Les droits restent contrôlés par le serveur | Oui (avec accord) |
| B24 | Site WordPress actuel | Le nouveau BurkiBuy remplace le site WordPress de burkibuy.com quand il est prêt ; rien n'est à reprendre (vendeurs, articles, comptes, commandes). D'ici là les deux partagent la même adresse, choix confirmé le 25/12/2026 à 03:12 | Oui (avec accord) |
| B25 | Textes publics | Aucun texte ni description sur la console dans les pages publiques. L'entrée « Console BurkiBuy » n'apparaît que dans le menu des membres de l'équipe | Oui (avec accord) |
| B26 | Identité | Coordonnées de BurkiBuy partout : Ouagadougou, 65 25 82 01, contact@burkibuy.com, réglables dans Paramètres › Identité. FasoSoft ne paraît plus que dans « Développé par FasoSoft » (demande du 25/12/2026 à 09:59) | Oui (avec accord) |
| B27 | Texte sur vert | Texte et icônes en blanc sur tout fond vert plein, sur Android, le Web, les e-mails et les exports. Le vert de validation passe de `#10B981` à `#047857` pour que le blanc reste lisible. Remplace D2 (texte noir) | Oui (avec accord) |
| B28 | Conditions des vendeurs | Texte public « Conditions des vendeurs », écrit à partir des décisions B5 à B19, accepté à l'ouverture d'une boutique et modifiable dans Textes juridiques. Les CGU disent maintenant que BurkiBuy réunit plusieurs vendeurs | Oui (texte approuvé le 25/12/2026 à 11:15) |
| B29 | Commission visible | Le taux général est montré avant l'ouverture d'une boutique, et le taux appliqué dans Réglages de la boutique. Tant qu'il n'est pas réglé, aucun chiffre n'est affiché | Oui |
| B30 | Réglages de départ | Commission générale 5 % ; livraison 6 h à Ouagadougou et 24 h ailleurs (remplace D34) ; Orange Money 65 25 82 01 et Moov Money 53 82 61 61 au nom de BurkiBuy ; nom légal BURKIBUY ; le 65 25 82 01 est aussi le WhatsApp ; conditions des vendeurs approuvées (réponses du 25/12/2026 à 11:15). Confirmé à 12:37 : le 65 est chez Orange et le 53 chez Moov ; pas d'heures de livraison, le délai de 6 h court jour et nuit. Tout reste réglable dans Paramètres | Oui (avec accord) |
| B31 | Jaune de mise en valeur | Demande du 25/12/2026 à 11:49. Texte et icônes à mettre en valeur en jaune `#FFE15A` (jeton `highlight`) sur le vert BurkiBuy ou sur fond foncé, jamais sur blanc ; le jaune du logo `#EDC307` sert de fond aux compteurs et aux étiquettes, avec un texte noir. Le reste du texte sur vert reste blanc (B27). Contrastes gardés par un test | Oui (avec accord) |
| B32 | Qui livre | Au départ, chaque vendeur livre ses commandes. BurkiBuy peut prendre une ville ou un vendeur à sa charge depuis la console (précise B10, accord du 25/12/2026 à 13:32) | Console |
| B33 | Frais de livraison | Ils vont à celui qui livre, sans commission dessus | Oui (avec accord) |
| B34 | Commande sans réponse | Rappel au vendeur après 2 h, alerte à BurkiBuy après 6 h, sans annulation automatique | Console (durées) |
| B35 | Délais par vendeur | 6 h quand la boutique et le client sont tous deux à Ouagadougou, 24 h sinon (précise B30) | Console |
| B36 | Refus et annulation | Le vendeur peut refuser avec un motif : seule sa part est annulée, et BurkiBuy rembourse si elle était payée. Le client annule la part d'un vendeur tant qu'elle n'est pas confirmée (maquettes V2 validées le 25/12/2026 à 14:05) | Non |
| B37 | Paiement d'une commande à plusieurs vendeurs | À la réception, chaque vendeur est payé séparément ; en avance, un seul paiement mobile à BurkiBuy pour toute la commande | Non |
| B38 | Vendeur en retard | BurkiBuy peut le relancer, confirmer à sa place ou annuler sa part | Droits « Gérer » et « Annuler les commandes » |
| B39 | Frais de livraison de départ | 1 000 F dans toutes les villes ; un montant plus élevé se règle ville par ville (ferme O12) | Console |
| B40 | Numéros de commande | « BB-000123 » ; « -1 », « -2 » par vendeur seulement quand il y en a plusieurs (ferme O13) | Console (préfixe) |
| B41 | Versements aux vendeurs | Montant minimum 5 000 F ; BurkiBuy verse en 24 h au plus après la demande, moins si possible (réponses du 25/12/2026 à 15:09) | Console |
| B42 | Commission due sur les espèces | Limite de dette avant blocage de la boutique (même réponse, précise B9). Montant : B43 | Console |
| B43 | Limite de dette et blocage | 10 000 F. Le vendeur est prévenu à 80 %. À la limite : articles cachés, plus de nouvelles commandes, commandes en cours terminées normalement ; la boutique rouvre seule dès que BurkiBuy a vérifié le règlement (maquettes V3 validées le 25/12/2026 à 15:29, ferme O14) | Console |
| B44 | Ordre des lots | L'argent des vendeurs d'abord, le site Web client ensuite (même réponse) | Non |
| B45 | Retour d'une vente payée en espèces au vendeur | Le vendeur rend lui-même l'argent au client ; la commission est annulée (réponse du 25/12/2026 à 16:36, ferme O15). Il reçoit la somme à rendre par notification | Non |
| B46 | Fermeture d'une boutique | Après le dernier versement et le règlement de toute somme due ; phrase ajoutée à l'article 9 des conditions des vendeurs (même réponse, ferme O16) | Textes juridiques |
| B47 | Ouverture du site client | Il reste sur `burkibuy.com/app` pour les essais, puis remplace le site WordPress quand Toussaint le demande (même réponse, précise B24) | Oui (avec accord) |
| B48 | Forme du site client | Vraie place de marché : barre de recherche, menu des rayons, raccourcis, ventes flash, marques, boutiques, filtres. Vingt maquettes validées le 25/12/2026 à 17:48 | Non |
| B49 | Rayons de départ | Les dix rayons des maquettes validées, créés par la migration ; noms, images, ordre et sous-rayons se changent dans la console | Oui |
| B50 | Mot « rayon » | Remplacé par « produits » sur le site et dans ses réglages : « Tous les produits », adresses `/produits` et `/produits/…` (les anciennes `/rayon…` y renvoient). Demande du 25/12/2026 à 18:54 | Non |
| B51 | « Ma boutique » sur le Web | Dix-sept maquettes « WEB-V-… » et « WEB-M-V-… » validées le 25/12/2026 à 19:29 | Non |
| B52 | Marques et types de produits | Intégrés sans maquette à la demande du porteur de projet (25/12/2026 à 20:51). Le vendeur choisit une marque dans la liste ou en propose une ; l'équipe accepte, corrige, réunit ou refuse avec un motif. L'article se vend sans attendre : seule la marque reste cachée. 73 types de produits de départ, modifiables dans la console | Non |
| B53 | Accueil de l'application | L'application garde un accueil qui lui est propre, différent de celui du site (25/12/2026 à 21:48). Maquettes APP-Accueil, APP-Categories et APP-Boutiques validées le 25/12/2026 à 22:45 | Non |
| B54 | Conditions des vendeurs, article 6 | Phrase ajoutée : « Si le client vous a payé en espèces, vous lui rendez vous-même l'argent d'un retour accepté. » (25/12/2026 à 21:48) | Non |
| B55 | APK | Un lien APK est donné seulement quand l'application a changé (25/12/2026 à 21:48) | Non |
| B56 | Hauteur des cartes articles | Carte peu haute sur le site et dans l'application (25/12/2026 à 22:19) : photo en largeur, visible en entier ; cœur, panier et remise sur la photo ; marque et nom ensemble ; prix et ancien prix sur une ligne ; avis et livraison sur la même ligne. Les maquettes de cartes plus hautes sont remplacées | Non |
| B57 | Contester un refus | Après le refus d'un retour par le vendeur, le client a 3 jours pour demander l'avis de BurkiBuy ; l'argent de la vente reste bloqué pendant ce temps (25/12/2026 à 22:45) | Oui (`returns.contest_days`) |
| B58 | Transport d'un article rendu | À la charge du client, affiché au client et au vendeur (25/12/2026 à 22:45) | Oui (`returns.client_pays`) |
| B59 | Articles de l'accueil | Ni cœur ni panier sur les cartes de l'accueil, site et application ; ils restent dans les listes et la recherche du site (25/12/2026 à 22:45) | Non |
| B60 | Reprise de l'ancien burkibuy.com | Les boutiques qui ont des articles sont reprises : FS SHOP (5 articles) et la boutique officielle BurkiBuy (4). Stock 25 quand l'ancien site n'en donnait pas. Remplace « rien à reprendre » du 25/12/2026 (demande du 26/12/2026 à 00:49) | Non |
| B61 | Note, avis et ventes d'un article | Fiche : étoiles, nombre d'avis, nombre de ventes. Accueil : étoiles et ventes, sans le nombre d'avis. Affichés même à zéro (« Aucun avis », « 0 vendu ») ; description juste après la quantité (26/12/2026 à 01:48) | Oui (`shop.sales_badge_min` : 0 = toujours, cartes et fiche) |
| B62 | Modifier depuis la fiche | Crayon à côté du nom : le vendeur sur ses articles, l'équipe du catalogue sur ceux de la boutique BurkiBuy, site et application (26/12/2026 à 01:48) | Par les droits |
| B63 | Audit de l'application | Les 15 points sont corrigés sans maquette, à la demande du client (26/12/2026 à 08:13). « Nouvel article » : photos, nom, prix, catégorie, marque, description, stock, tailles, couleurs, promotion ; photos choisies avant la création | Non |
| B64 | Réponses aux avis | Signées par la boutique ou par BurkiBuy. Le vendeur répond aux avis de ses articles, sauf si BurkiBuy a déjà répondu | Oui : Place de marché, « Ils répondent aux avis » |
| B65 | Un seul style | Filtres arrondis et verts, texte blanc ; boutons au même arrondi ; prix en « F » ; ventes flash en rouge ; vert de succès = vert de la marque (#306E35), application et console | Non |
| B66 | Frais de livraison sur la fiche | Montant affiché dès que la ville est connue, même sans compte (`delivery_fee_for`) | Par les frais de livraison |
| B67 | Taille de l'APK | Téléphones ARM 32 et 64 bits seulement : pas d'émulateur PC | Non |
| B68 | Inviter l'équipe depuis l'application | Liste des invitations, inviter, prévenir par WhatsApp ou copie, renvoyer, annuler (maquettes V5-A-Equipe, Inviter, Prevenir et Invitation validées le 26/12/2026 à 10:31). La personne accepte dans Compte. On ne donne que les rôles dont on a tous les droits | Durée et message : Place de marché, Équipe |
| B69 | APK plus léger | Moteurs compressés dans l'APK et symboles de débogage gardés à part (demande du client, 26/12/2026 à 22:24). Mêmes téléphones, même lien | Non |
| B70 | Notifications sur le téléphone | Firebase, configuré par deux secrets GitHub (`GOOGLE_SERVICES_JSON`, `FIREBASE_SERVICE_ACCOUNT`), rien dans le dépôt. Icône sac, vert BurkiBuy, catégorie Android « Commandes et messages » avec son. Prêt le 26/12/2026, actif dès que les secrets sont saisis | Par canal et par type, console ; par personne, préférences |
| B71 | E-mail d'invitation de l'équipe | Inviter ou renvoyer envoie un e-mail à la personne : objet « BurkiBuy vous invite dans son équipe », texte du réglage « Message à la personne invitée », sans bouton (l'application n'est pas encore sur le Play Store). Envoyé avec les e-mails de commande, dans le quota du jour. Annuler retire l'e-mail pas encore parti. État de l'e-mail visible dans la liste et sur l'invitation | Oui : Place de marché, Équipe, « Envoyer l'invitation par e-mail » |
| B72 | Choix et caractéristiques selon le type de produit | Plus de tailles et couleurs imposées. Chaque type de produit a un modèle : choix du client (Stockage, RAM, Couleur, Taille, Pointure, Poids, Contenance, Puissance…) et caractéristiques (État, Garantie, Écran, Origine…), en liste ou texte libre, éventuellement obligatoires. Choix sans limite (300 combinaisons au plus), valeurs libres du vendeur, prix par combinaison des choix qui changent le prix (ex. S22 Ultra 512 Go + 12 Go à 340 000 F, 512 Go + 8 Go à 300 000 F), combinaison « Indisponible ». Stock global conservé (D73). Modèles de départ pour les 73 types (validés le 27/12/2026) : Stockage + RAM + Couleur pour smartphones, tablettes et ordinateurs, État obligatoire en électronique. Articles d'avant : tailles et couleurs reprises en choix « Taille » et « Couleur » | Oui : Catalogue, Catégories, « Choix et caractéristiques » de chaque catégorie ou type |
| B73 | Bouton des e-mails aux clients | Mène au téléchargement de l'APK Android (BurkiBuy n'est pas encore sur le Play Store), texte « Télécharger l’application ». Lien vide : celui de l'application (Partage). E-mails aux clients toujours coupés pour l'instant, reçu PDF joint (réponses du 27/12/2026 à 06:05) | Oui : E-mails aux clients, « Texte du bouton » et « Lien du bouton » |
| B74 | Tâches gardées par Toussaint | Faits à la main par Toussaint, sans lot de développement : activation des e-mails de suivi aux clients (console, E-mails aux clients), IFU et RCCM (Paramètres › Identité), informations des articles repris (photos, tailles, prix de l'atiéké en 2 et 5 kg). Connexion par numéro de téléphone : pas pour le moment (réponses du 27/12/2026 à 06:42 et 06:44) | Oui : console |
| B75 | Menus sans doublon | Demande du 27/12/2026 à 06:49. Application, « Mon compte » : une seule entrée par page (compteurs Points, Favoris, Adresses ; commandes et retours dans « Mes commandes » ; Mes informations, Mot de passe, Notifications, Animations et sons, Conditions et Supprimer mon compte dans Réglages ; « Se déconnecter » reste sur Mon compte). Console de l'application : réglages de la place de marché et paiement mobile seulement dans Paramètres, guides des tailles seulement dans « Plus ». « Tailles proposées » retiré des Paramètres (les tailles viennent du type de produit, B72). Console : « Vendeurs » devient « Boutiques » (application et Web) | Oui (avec accord) |
| B76 | Design mixte de l'application | Maquettes KM validées le 27/12/2026 à 20:15. Barre du bas : Accueil · Catégories · Articles (gros bouton rond vert au centre, icône jaune) · Boutiques · Compte. Panier : icône avec compteur en haut à droite de l'accueil, des catégories, des articles, des boutiques et du compte ; il s'ouvre en page (en-tête vert « Panier (n) »). Plus d'onglet Commandes : « Mes commandes » s'ouvre depuis le Compte. Accueil et Catégories : écrans actuels. Articles (concept A) : en-tête vert, Trier, filtres, pastilles de catégories, grille qui s'allonge au fil du défilement. Boutiques (concept B) : en-tête blanc, recherche, pastilles Toutes, Vérifiées, villes ; cartes à bandeau de couleur, logo, badge, ville, note, articles et aperçu. Compte (concept A) : panier à la place de la roue, réglages directement sur la page (Mon compte, Ce téléphone, Aide), « Supprimer mon compte » en bas ; plus d'invitation « Ouvrir ma boutique » (le bouton Vendre de l'accueil suffit) ; un vendeur a un bouton « Ma boutique ». « Créer » n'est plus dans la barre (personnalisation en pause, « Mes créations » reste dans le Compte si elle revient) | Oui (avec accord) |
| B77 | Compte au concept A, avec ou sans compte | Remarque du 27/12/2026 à 21:18. Compte connecté : rond jaune aux initiales (ou photo), ville de l'adresse par défaut et numéro, boutons carrés translucides Modifier et Panier, compteurs translucides aux chiffres jaunes, « Mes commandes » avec icônes vertes et « Tout voir » en vert ; mêmes étapes qu'avant (À payer, En préparation, En livraison, À noter, Retours). Compte invité : même en-tête vert, qui ne passe plus sous l'heure du téléphone, avec panier ; « Créer un compte » en jaune, « Se connecter » ; groupes Mes commandes (Retrouver ma commande), Ce téléphone, Aide ; « Avec un compte » verrouillé (corrigé sans maquette, dans le style validé) | Oui (avec accord) |
| B78 | « Tous les articles » au concept C | Demande du 27/12/2026 à 22:54 (maquette KC-Articles). En-tête blanc : titre, recherche, filtres, panier ; pastilles à coins arrondis (Trier, filtres actifs, Tous, catégories), la pastille choisie en vert ; une ligne par article : photo à gauche, boutique en vert, nom, prix et ancien prix, note et ventes, livraison rapide ou « Indisponible ». La liste s'allonge toujours au fil du défilement. La barre du bas reste celle du design mixte (B76) ; les autres écrans sont inchangés | Oui (avec accord) |
| B79 | Paiement par boutique | Demandes du 29/12/2026 (13:35, 14:06, 14:19, 14:27, 14:30), maquettes P- validées à 14:34. Paiement à la livraison réglé par BurkiBuy pour chaque boutique (console, fiche de la boutique) ; une nouvelle boutique l'a coupé, sauf réglage « Paiement à la livraison pour les nouvelles boutiques » ; les boutiques déjà ouvertes le gardent. Le client choisit boutique par boutique : à la livraison ou maintenant ; une boutique sans paiement à la livraison se paie à la commande, et ne reçoit la commande qu'après le paiement vérifié par BurkiBuy. Le vendeur ne voit que sa partie, jamais le total d'une commande à plusieurs boutiques. Capture commune : l'équipe coche les parties payées, leur somme doit égaler le montant validé. « Payer » ouvre directement le paiement (code du réglage mobile money) ; logos officiels Orange Money et Moov Money partout où un de ces moyens apparaît. Le client confirme « J'ai bien reçu » (et les espèces remises) ; il garde ensuite son droit de retour. Réglage « Argent disponible dès la confirmation du client » (allumé) ; sans confirmation, l'argent attend le délai de retour. Délai de retour : 1 jour au moins (au lieu de 7, D35 et B11), le défaut reste 7 jours ; réglage « Sans délai de retour (tests) » avec un bandeau d'alerte dans les consoles. « Versement » devient « retrait » et « demande de retrait » partout, conditions des vendeurs comprises | Oui (avec accord) |
| B80 | « Terminée » au lieu de « Clôturée » | Demande du 29/12/2026 à 16:25. Le statut d'une commande remise et payée s'appelle « Terminée » partout : consoles, exports, journal de la commande, CGU (« La commande est soldée et terminée lorsque le total est payé »). « Clôture de caisse » ne change pas : c'est une autre notion | Oui (avec accord) |
| B81 | Lot C1 de l'audit des consoles : chiffres, attente de paiement, erreurs | Décisions du 29/12/2026 (17:08, 17:18, 17:26), maquettes C1 et planche Repères validées. Lots dans l'ordre C1 à C5 ; outils de l'atelier de tee-shirts retirés (lot C2) ; menu Web en vert foncé (lot C5). Une définition par chiffre, la même sur les deux consoles : Ventes, Encaissé par BurkiBuy, Encaissé par les vendeurs, « Pour les vendeurs » (nom choisi à la place de « À reverser » : argent disponible des vendeurs et retraits demandés), Reste à encaisser (commandes remises non payées), À payer à la livraison. Stock bas : boutique BurkiBuy seulement, même compte que la liste ; les ruptures des vendeurs iront sur leur fiche (lot C3). Commande payée à la commande et pas encore payée : onglet « Attendent le paiement », pas d'action de vendeur, rappel au client une fois par heure au plus, pas d'annulation automatique. Une liste qui ne se charge pas : phrase en français, « Réessayer », erreur signalée au journal ; page introuvable en français sur Android. Une icône par notion et une couleur par sens (vert argent et terminé, ambre attente, bleu en cours, rouge problème seulement, gris neutre) ; liens de la console Web en vert | Oui (avec accord) |
| B82 | Lot C2 de l'audit des consoles : organisation des menus et des paramètres | Décisions du 29/12/2026 (18:12 et 18:24), maquettes C2 validées. Mêmes groupes de menu sur le Web et dans « Plus » : Pilotage, Commandes, Place de marché, Catalogue, Vitrine, Administration. Captures à vérifier : entrée à part avec son compteur ; Paiements devient « Encaissements et caisse » ; Retraits devient « Retraits et sommes dues » ; Avis et Marques dans Place de marché ; Données de test en bas d'Administration. Outils de l'atelier retirés des deux consoles et du parcours client (production, fichiers de production, personnalisation, tarification, éditeur, Mes créations, modèles, 3D) ; les données restent en base ; Guide des tailles gardé dans Catalogue. Paramètres en liste sur le Web, dans l'ordre de l'application ; réglages de la place de marché sur une seule page (sommaire sur le Web), un seul « Enregistrer ». La barre du bas de l'application et l'affichage des boutiques ne changent pas | Oui (avec accord) |
| B83 | Lot C3 de l'audit des consoles : place de marché | Décisions du 29/12/2026 (19:5x et 20:19), maquettes C3 validées. Fiche d'une boutique sur les deux consoles : propriétaire montré même sans nom (adresse et téléphone du compte, « Profil incomplet »), chiffres de la période (30 jours, ce mois, mois dernier, cette année : ventes, commission, note, annulées, retours), ruptures de stock (article en ligne à 0 seulement), relevés mensuels, historique. Relevé mensuel du vendeur en PDF, à télécharger dans Mon argent et depuis la fiche ; notification au vendeur les trois premiers jours du mois. Rappels « J'ai bien reçu » au client : 24 h puis 48 h après la remise, réglables (0 : un seul rappel), boutons « J'ai bien reçu » et « Un problème » dans le rappel sur l'application. Catégorie obligatoire pour publier ; les articles déjà en ligne sans catégorie restent en ligne et la reçoivent à leur prochaine modification ; filtre « Sans catégorie » dans le catalogue Web | Oui (avec accord) |
| B84 | Lot C4 de l'audit des consoles : statistiques | Décisions du 29/12/2026 (21:2x et 21:36), maquettes C4 validées. Nouvel onglet Statistiques › Place de marché sur les deux consoles : ventes de toutes les boutiques (parties livrées et payées, retours déduits), commission et taux moyen, part de la boutique BurkiBuy, argent (encaissé par BurkiBuy, par les vendeurs, pour les vendeurs, dû), boutiques actives, nouvelles et suspendues, les 5 meilleures et 5 « à surveiller » (annulations par le vendeur ou faute de réponse, retards, signalements ouverts), qualité du service, paiement à la commande ou à la livraison (une fois par boutique). « Bénéfice » devient « Gain de BurkiBuy » (« Gain » sur l'application) : commission sur les ventes des vendeurs + marge de la boutique BurkiBuy − dépenses ; frais de livraison non comptés ; marges par article et catégorie limitées à la boutique BurkiBuy. Graphique par jour du tableau de bord : l'encaissé compte aussi les espèces des vendeurs, le maximum est en francs | Oui (avec accord) |
| B85 | Lot C5 de l'audit des consoles : visuel | Décision du 29/12/2026 (22:19) : intégrer sans maquette. Menu Web et en-têtes sombres de la console Android en vert très foncé (#12351A) au lieu du bleu nuit ; rouge réservé aux problèmes ; une seule pastille d'état par console, mêmes couleurs d'étape sur le Web et l'application ; textes entiers au lieu de coupés, dates courtes « 29/12 · 16:29 » dans les listes de commandes ; 12 px au moins ; sac au lieu du tee-shirt ou du cintre pour un article ; commandes Web en cartes sous 1 100 px, une carte touchée ouvre la commande ; « Non payé » écrit et icône de billet pour les espèces sur l'application ; trait de couleur sans explication retiré des cartes de commande. Barres de navigation du client et de Ma boutique inchangées | Oui (demandé) |
| B86 | CGU de la place de marché en ligne | Réponses du 29/12/2026 (23:02) et accord de mise en ligne (23:07). Version 2026-12-29, à la place de celle du 26/12/2026 : rôle des boutiques et de BurkiBuy, commande par part de boutique, paiement boutique par boutique (B79), « J'ai bien reçu », retours (alimentaire et produits de beauté ouverts exclus, sauf défaut), aucune garantie si le paiement est fait en dehors de BurkiBuy (articles 8, 9 et 14). RCCM et IFU absents tant qu'ils ne sont pas obtenus. Chaque compte accepte la nouvelle version à sa prochaine ouverture. Migration 20261229260000 | Oui (Textes juridiques) |
| B87 | Ma boutique : statistiques du vendeur, livraison hors de l'argent, listes complètes | Demande du 30/12/2026 (00:24), maquettes V2 validées (00:46) avec « Commission déduite » sans pourcentage sur Ma boutique. **Livraison** (réponse « payés au livreur en espèces ») : à l'avance, le client ne paie que les articles ; `orders.delivery_apart` et `private.order_due` donnent le montant dû sans la livraison (paiements, captures, reçus, impayés, clôtures). Elle ne compte ni dans les ventes, ni dans la commission, ni dans l'argent du vendeur, ni dans les ventes des statistiques de l'équipe ; elle s'affiche à part, « pour le livreur ». Le réglage `delivery.fee_to_carrier` n'a plus d'effet et sort des écrans. **Anciens soldes** (réponse « oui, corriger ») : ligne « Correction » sur les ventes terminées payées à l'avance ; ventes en espèces inchangées. Les commandes déjà payées livraison comprise, ou avec une capture en vérification, gardent leur total. **Statistiques** : `my_shop_stats(du, au)`, réservée au propriétaire. **Listes** : « Toutes » / « Tous » en premier et par défaut (commandes et retours du vendeur ; retours, captures et retraits de l'équipe). CGU (article 8) à préciser, à soumettre. Migration 20261230100000, test 100 | Oui (demandé) |
| B88 | Avis compacts avec photo ou anonymes, aperçu à l'appui partout, marques et dates de promotion plus petites | Demande du 30/12/2026 (03:44), corrections d'écrans existants, sans maquette. **Avis** : note et cinq barres fines côte à côte, filtres seulement s'ils servent ; photo du client (sinon ses initiales) à côté de l'avis. Case « Avis anonyme » dans le formulaire (`product_reviews.anonymous`, `submit_review(p_anonymous)`) : initiales à la place de la photo, nom réduit à ses premières et dernières lettres (« A*i Z***o »), masqué par la base ; l'équipe voit toujours l'auteur. Les avis déjà publiés restent non anonymes et montrent la photo ; le client peut changer avec « Modifier mon avis ». Limite connue : le chemin des photos jointes à un avis anonyme contient l'identifiant technique du compte. **Aperçu** : fonction `peek(genre, id, côté)` ; un nom souligné (article, boutique, commande, client) ouvre une carte sous la ligne, ou en bas de l'écran sur Android quand la ligne n'est pas une liste ; appui long sur les cartes d'articles et de boutiques (l'appui simple ouvre la page). Le vendeur ne voit ni le téléphone ni la fiche du client. **Tailles** : logos de marque 24 px et noms 14 px ; dates de promotion à la même petite taille, sur une ligne. | Oui (demandé) |
| B89 | Articles ajoutés à FS SHOP | Demande du 30/12/2026 (04:33 et 04:36) : 3 articles par catégorie principale, plus un PC et trois consoles, mis en vente tout de suite, avec choix et caractéristiques. 34 articles, stock 25, dessin « Photo à venir » que Toussaint remplace. Prix par combinaison et caractéristiques proposés, à contrôler par lui. Aucune garantie inscrite. Les consoles sont rangées directement dans « Téléphone et électronique », faute de type dédié | Oui |
| B90 | Type « Consoles et jeux vidéo » | Accord du 30/12/2026 (04:42) : 74e type, sous « Téléphone et électronique » (migration 20261230120000). Modèle : choix Stockage (change le prix) et Couleur ; caractéristiques État (obligatoire), Garantie et Plateforme. Les trois consoles de FS SHOP y sont rangées (remplace leur place dans B89) | Oui, dans la console |
| B91 | Articles de B89 marqués « test » | Demande du 30/12/2026 (04:50) : les 34 articles ajoutés à FS SHOP portent la marque `is_test` (workflow `reprise-boutiques`, action `marquer-test`, liste `complement`). Ils restent visibles et commandables ; ils s'effacent ensemble dans Administration › Données de test. Limite connue : une commande de test déjà inscrite dans l'argent d'une boutique (`shop_ledger`) bloque l'effacement des commandes | Oui |
| B92 | Rappel « J'ai bien reçu » après confirmation | Signalé le 30/12/2026 (08:04) : les boutons revenaient à l'actualisation, pour toute commande, car la confirmation n'était pas notée sur la notification. Elle devient « Réception confirmée » et lue, quel que soit l'écran où le client confirme ; les anciens rappels sont corrigés (migration 20261230130000). Texte modifiable dans les modèles de notification | Texte |
| B93 | Effacement des données de test | Accord du 30/12/2026 (08:11) ; badge « Test » et blocage des commandes refusés (08:08). L'effacement retire aussi l'argent des commandes de test du solde des boutiques, reprend leurs points de fidélité et rouvre une boutique bloquée par une dette de test ; noté au journal (`test_purge`). Une vraie vente n'est jamais effacée : un achat qui contient un vrai article est gardé en entier, et son article de test est retiré de la vente (remplace la limite de B91). Refus si la boutique a déjà demandé ou reçu cet argent. Migration 20261230140000 | Non |
| B94 | CGU : livraison payée au livreur, avis avec photo ou anonymes | Accord du 30/12/2026 (08:47). Version 2026-12-30, à la place de celle du 29/12/2026. Article 8 : frais de livraison en espèces au livreur, à la réception, hors du paiement à l'avance ; paiement en plusieurs fois « jusqu'au total des articles ». Article 10 : photo de profil avec l'avis, ou « Avis anonyme » (B88). Chaque compte accepte la nouvelle version à sa prochaine ouverture. Politique de confidentialité : voir B95. Migration 20261230150000 | Oui (Textes juridiques) |
| B95 | Politique de confidentialité : photo de profil à côté de l'avis | Accord du 30/12/2026 (09:47). Version 2026-12-30, à la place de 2026-12-25.2 : photo de profil visible de tous à côté d'un avis, ou « Avis anonyme » (B88). Aucune nouvelle acceptation demandée. Migration 20261230160000 | Oui (Textes juridiques) |
| B96 | Modifier un article de test depuis la console | Signalé le 30/12/2026 (09:49). Un article de boutique ouvert dans la console affichait « Produit enregistré » sans rien changer (ligne écartée par la RLS, sans erreur). L'équipe du catalogue peut maintenant modifier les articles « de test » et ceux de sa propre boutique ; pour les vrais articles des autres boutiques, le réglage « L'équipe modifie leurs articles » décide toujours (coupé). Sans droit : message clair, et pas de bouton « Ouvrir l'article » dans l'aperçu. Migration 20261230170000, test 102 | Oui (Place de marché) |
| B97 | Page boutique épurée et bannière | Maquettes B5 validées le 30/12/2026 (10:42). Page boutique, application et site : en-tête court, catégories principales seulement (types en puces sous la catégorie choisie), onglet Promotions s'il y en a, recherche dans toute la boutique, tri, articles tout de suite ; description, avis, partage, question et signalement dans « Informations » (« À propos » sur le site). Bannière : une image 3 pour 1 par boutique, facultative, recadrée par le vendeur, en ligne sans contrôle préalable ; sans bannière, aucun espace vide. Sur un ordinateur elle est haute de 240 px : le haut et le bas sont coupés, le vendeur est prévenu au recadrage. Console : `marketplace.banners_enabled` (oui), `marketplace.banners_verified_only` (non) ; retrait avec motif, vendeur prévenu, noté dans l'historique (`admin_remove_shop_banner`, droit shops.manage). La colonne n'est pas lisible directement : `site_shop` applique les réglages. La barre du bas et la liste des boutiques ne changent pas. | Oui (maquettes B5) |
| B98 | Lot 1, corrections rapides | Demandes du 30/12/2026 (12:29 à 14:03), maquettes L1 validées à 14:34. Photos : plusieurs à la fois pour un article (sélecteur de photos d'Android, `useAndroidPhotoPicker`), avec aperçu et couleur. Choix : plusieurs valeurs en une fois, séparées par un point-virgule ; les couleurs s'ajoutent à la suite, chacune avec sa teinte ; le modèle d'un type, dans la console, suit la même règle. « Vente flash » devient « Promo » : toutes les promotions, celle qui finit la première d'abord ; clignotement réglable (`promo.blink`), jamais si les animations sont réduites ; `site.flash_days` ne règle plus que le compte à rebours (60 jours). Image d'un article affichée en entier. Téléchargement d'une ou de toutes les images depuis le plein écran, filigrane « BurkiBuy - boutique » seulement sur l'image téléchargée, original intact, réglable (`product.image_download`). Recherche toujours visible au-dessus des listes, application, site et console. « Demande de badge » devient « Demande de vérification » (le badge garde son nom). Texte long : 120 px au moins. Console Web : Voir le site, Animations et sons, Se déconnecter sous la photo et le nom. Alerte de sécurité GitHub (minimatch, gravité moyenne) corrigée. Suite en quatre lots : listes, console, vendeurs, nouveaux réglages. | Oui (maquettes L1) |
| B99 | Bas du menu de la console Web | Demande du 30/12/2026 (15:26) : « Voir le site », « Animations et sons » et « Se déconnecter » en icônes seules, sur une ligne, sous la photo et le nom ; leur nom au survol et pour les lecteurs d'écran. Remplace la maquette L1-12. Filtres du journal remis sur une ligne. | Oui |
| B100 | Lot 2 : les listes | Maquettes L2-1 à L2-10 validées le 30/12/2026 (15:41). Même barre partout (chercher, regrouper, trier, filtrer), sélection avec « tout sélectionner » et barre d'actions en bas (petit nom sous chaque icône), une icône et une couleur par action. Commandes, retraits, retours et avis par boutique, livraisons par livreur, journal par jour ; les deux premiers groupes sont ouverts. Le détail d'une ligne s'ouvre par-dessus la liste. Articles : toutes les boutiques dans une liste ; un article géré par son vendeur ne se modifie que si « L'équipe modifie leurs articles » est activé. Suppression en groupe toujours confirmée : un article déjà vendu (même dans une commande annulée) ou acheté à un fournisseur est archivé, un article retiré par BurkiBuy n'est pas effacé par son vendeur. Le choix d'un article dans une commande, une promotion ou une annonce reste limité à ceux de BurkiBuy. | Oui |
| B101 | Lot 3 : la console plus belle | Maquettes L3-1 à L3-16 validées le 30/12/2026 (17:24). Accueil épuré : encaissé, ventes et part des vendeurs sur 7 jours, puis ce qui attend, un sujet par ligne ; les autres chiffres sont dans Statistiques. Paramètres : recherche, sections et barre « réglages modifiés ». Fiche d'un client et d'une boutique à onglets, dans une fenêtre par-dessus la liste sur le Web ; un onglet demande le droit correspondant ; la boutique de BurkiBuy n'a ni commission ni suspension. « Relancer » un vendeur : une fois par heure au plus (`admin_remind_shop`). Avis épurés, sans réponse mis en avant. Notifications filtrées par sujet. Annonces : modèles, page ouverte (accueil, promo, nouveautés, boutiques, article), envoi programmé et annulable, nombre de lues ; la limite par semaine est vérifiée à la date d'envoi. Textes juridiques : l'aperçu suit la rédaction. Journal : phrases, couleurs et icônes écrites par le serveur, export. Corrigé au passage : la liste des messages automatiques ne s'affichait plus sur le Web. La ligne « Sexe » du client attend le lot 5. | Oui |
| B102 | Lot 4 : les vendeurs | Maquettes L4-1 à L4-23 et quatre propositions validées le 30/12/2026 (18:45). 1. Code de réduction d'un vendeur : à sa charge, commission sur le prix réduit, valable dans sa seule boutique. 2. Boutique fermée le soir ou un jour férié : le client peut commander, le délai de confirmation s'arrête à la fermeture et repart à l'ouverture. 3. Code et promotion sur le même article : pas de cumul, la plus forte réduction gagne (codes des vendeurs ; ceux de BurkiBuy gardent leur règle). 4. Lien court créé du nom de la boutique, permanent, sous `/app/` tant que la racine du domaine sert l'ancien site ; les adresses du site sont réservées. Aussi : pause avec alerte de réouverture, horaires et jours fermés, délai de préparation, seuil de stock, remerciement, notifications au choix, compte de retrait par défaut, promotions sur plusieurs articles, avis, clients sans numéro, partage (lien, QR code, affiche), aide modifiable dans les paramètres, détail de chaque mouvement d'argent et reçu de retrait. Huit modèles de bannières pour l'accueil, cinq pour les vendeurs ; titre, texte et fond restent enregistrés pour les anciennes versions de l'application. Chaque option se coupe dans Paramètres, Place de marché. | Oui |
| B103 | Lot 5 : réglages, préférences, alertes et sexe | Maquettes L5-1 à L5-22 et six propositions validées le 30/12/2026 (20:40), sauf « Compte » (L5-12) : la page Compte ne change pas ; « Mes préférences » s'ouvre depuis Mes informations (Mon profil sur le Web), « Taille du texte » depuis Animations et sons. 1. Livraison offerte : boutique par boutique, après réduction (codes seulement), dans les villes choisies ; le livreur est toujours payé, par BurkiBuy au départ ou par la boutique. Payée par BurkiBuy, elle est affichée à part et n'est pas déduite du « Gain de BurkiBuy ». 2. Commande minimum par boutique, 0 au départ ; rien n'est demandé pour une boutique en pause. 3. Heures de service et jours fériés : les délais ne comptent que ces heures ; vides au départ, donc délais inchangés. 4. Commission : taux de la boutique, puis de la catégorie, puis général ; prochaines commandes seulement, taux gardé sur la commande. 5. Maintenance : confirmée en tapant FERMER ; clients arrêtés, paniers gardés, équipe et vendeurs gardent leurs commandes. 6. Sexe facultatif, vu de l'équipe seulement ; un groupe de moins de 5 personnes n'est pas détaillé. Aussi : bandeau d'information daté, alertes de l'équipe par rôle, alertes coupées par personne, résumé du soir (19 h), page d'ouverture au choix. Livraison offerte, bandeau et maintenance sont coupés à la mise en ligne. Confidentialité mise à jour (version 2026-12-31), sans nouvelle acceptation des CGU. | Oui |
| B104 | Compte épuré par profil et déconnexion confirmée | Proposition B retenue, maquettes CB-1 à CB-10 et CP-8 validées le 30/12/2026 (23:38), avec « Console d'administration » à la place de « Espace équipe » et de « Console BurkiBuy ». 1. Compte Android : la même page pour tous (commandes, achats, réglages, aide, déconnexion) ; seul le haut change : « Ma boutique » d'un vendeur, puis le travail d'un membre de l'équipe. 2. Les raccourcis suivent les droits : gérer les commandes donne « Commandes à traiter », sinon livrer donne « Livraisons à faire », sinon encaisser donne « Captures à vérifier » ; envoyer les retraits ajoute « Retraits à payer ». Qui gère l'équipe n'a que la console, avec le total à traiter. 3. « Page d'ouverture et alertes » s'ouvre aussi depuis Compte. « Mes préférences » quitte Mes informations, « Taille du texte » quitte Animations et sons. 4. Déconnexion confirmée partout : application, site, Ma boutique, console Web. 5. Web : la page Compte s'ouvre sur les commandes, une action par commande ; profil et préférences réunis dans « Réglages » (les anciennes adresses y mènent) ; changer de mot de passe envoie un lien par e-mail. Retirés : badge « Client fidèle » de l'en-tête, favoris en baisse de prix sur la première page du compte. | Oui |
| B105 | Marques courantes au Burkina | Liste validée le 31/12/2026 (00:00), sans Yamchi ni MariaTrans : 102 marques ajoutées et proposées aux vendeurs (migration 20261231000000). Sans logo pour l'instant. Le client ne voit que celles qui ont un article en vente. Ni alcool ni tabac | Oui, dans la console |
| B106 | Logos de 13 marques | Accord du 31/12/2026 (00:17) : Tecno, Infinix, itel, Samsung, Xiaomi, LG, Hisense, Nasco, Yamaha, Honda, Sony, Microsoft, Nintendo (`scripts/seed/marques/logos`, workflow `logos-marques`). Fichiers tirés des sites des marques, du distributeur pour Nasco, et des bibliothèques simple-icons et Iconify ; Infinix et Sony en noir. Un logo choisi dans la console n'est jamais remplacé. Logos : propriété de leurs marques, utilisés seulement pour les désigner | Oui, dans la console |
| B107 | Logos de 12 autres marques | Accord du 31/12/2026 (00:23) : Oppo, Huawei, Nokia, Oraimo, JBL, Dell, Lenovo, Canon, TCL, Sharp, Midea, Philips, mêmes règles que B106. Nokia : logo classique, celui des téléphones | Oui, dans la console |
| B108 | Logos de 15 autres marques | Accord du 31/12/2026 (00:30) : Suzuki, Toyota, Peugeot, Bajaj, TVS, KTM, Nike, Adidas, Puma, Nivea, Dove, Maggi, Nescafé, Coca-Cola, Dafani, mêmes règles que B106. Maggi : version ouest-africaine (étoile). Bajaj et Nescafé en noir. Colgate et Lafi : fichiers fournis par Toussaint (00:39), Lafi sans son slogan | Oui, dans la console |
| B109 | Logos de toutes les marques trouvées | Accord du 31/12/2026 (00:39) : 42 logos de plus, mêmes règles que B106. Ajoutés ensuite d'après les liens fournis par Toussaint (01:13) : Redmi, Huggies, Cerelac, SN Citec. Restent en texte, sans fichier fiable : Baseus, Remax, Kingston, Roch, Smart Technology, Syinix, Sun King, Apsonic, Sanili, Royal (électroménager), Vlisco, Signal, Palmolive, L'Oréal Paris, Jumbo (assaisonnement), Nido, Bonnet Rouge, SN Sosuco. Ne rien prendre sur snsosuco.com : site détourné par des paris en ligne | Oui, dans la console |
| B110 | Écran de démarrage et guide | Maquettes DG-1 à DG-10 validées le 31/12/2026 (00:36). Démarrage : étal, auvent, logo suspendu, slogan ; immobile si le téléphone demande moins d'animations. Première ouverture : « Suivez votre commande pas à pas », « Votre achat est protégé », puis quatre bulles sur l'accueil ; « Passer » mène à l'accueil. Revu depuis Compte › Aide. Réglage `app.guide` (textes, parties, tout couper) dans les deux consoles ; « Montrer » (`admin_show_guide_again`, permission Paramètres) le remontre une fois à tous. Les personnes qui avaient vu l'ancienne présentation ne le voient pas à la mise en ligne. Le nombre de jours suit `returns.window_days` ; retours fermés : la garantie n'est pas montrée. | Oui |
| B111 | Google Play : préparation | Demande du 31/12/2026 (01:15). Compte Play personnel créé avant 2023 (01:24) : pas de test fermé obligatoire de 14 jours. Workflow `play-store` : paquet AAB signé avec la clé BurkiBuy (clé d'envoi ; Google signe avec la sienne), version 1.0.0, versionCode 1000 + numéro d'exécution. L'envoi à Google est manuel, demande le secret `PLAY_SERVICE_ACCOUNT` et part en brouillon par défaut. Adresses à donner à Google : burkibuy.com/app/confidentialite et burkibuy.com/app/suppression-compte. | — |
| B112 | Logos des marques sur Android, notifications, confidentialité | Demandes du 31/12/2026 (01:44 et 01:46, sans maquette). Console Android › Marques : logo dans la liste, à ajouter, changer ou retirer, comme sur le Web. Application ouverte : vraie notification en haut de l'écran, dans une catégorie Android muette « Quand BurkiBuy est ouvert » (l'application joue ses sons selon le réglage de la personne, D108 gardé) ; le message de l'application reste si le téléphone bloque. Notifications bloquées : rappel sur l'accueil (fermé, il revient au bout de sept jours), dans Notifications et dans ses préférences, avec le bouton « Autoriser » vers le réglage du téléphone. Politique de confidentialité 2026-12-31.1 : documents de vérification des vendeurs ; aucune nouvelle acceptation demandée | Textes juridiques |
| B113 | Accueil de la console Android, « Market place », garanties de la fiche article | Demandes du 31/12/2026 (09:13), maquettes TV validées (09:21) : haut vert, proposition B (grand chiffre, puis trois colonnes ; définitions derrière « ? »). « Place de marché » devient « Market place » (consoles, journal, CGU) et « Retourner un article » devient « Retour/réclamation » (application, site, CGU) : correction mineure des CGU, aucune nouvelle acceptation. Fiche article, application et site : trois nouveaux textes, réglables ; « Espèces acceptées à la livraison » seulement si la boutique les accepte (le site l'annonçait partout). Compte d'un administrateur sans boutique : « Ma boutique » ouvre la boutique officielle BurkiBuy dans la console | Oui |
| B114 | Lot 10 : rendez-vous du jour (une notification par jour au plus, 18:30, sujet par jour, page « L'offre du jour », résultats), position sur la carte et repère vocal de 30 secondes, questions sur les articles. | Maquettes MK, GP et QA validées par Toussaint le 02/01/2027 à 03:35. Le compte à rebours suit la vraie fin de la promotion ; sans date de fin, aucun compte à rebours. Une annonce du jour remplace le rendez-vous, l'équipe ne le reçoit pas. Carte OpenStreetMap, sans compte Google. Position et voix effacées de la commande dès qu'elle est terminée. Numéros et liens masqués dans les questions. Tout se coupe depuis la console. Politique de confidentialité 2027-01-02, sans nouvelle acceptation. | Oui |
| B115 | Lot 11 : bon de bienvenue, parrainage, points de visite, rappel de panier oublié, ventes de saison | Idées validées par Toussaint le 02/01/2027 (03:35), intégrées sans maquette à sa demande (03:38). Ce qui coûte de l'argent est livré coupé, montants de départ à vérifier : bon de bienvenue 1 000 F dès 10 000 F pendant 7 jours ; parrainage 1 000 F et 1 000 F dès 10 000 F, 30 jours, 10 par mois ; 1 point par visite, 30 par mois. Un bon est un code personnel payé par BurkiBuy, une fois par personne et par numéro ; l'achat minimum vaut au moins deux fois le bon. Le parrainage est récompensé après la première commande livrée et la fin du délai de retour. Le panier oublié (ouvert, 24 h) part une seule fois et jamais le même jour qu'un autre message. Quatre ventes de saison 2027 prêtes et coupées, dates à vérifier. Politique de confidentialité 2027-01-02.1, sans nouvelle acceptation. | Oui |
| B116 | Notifications touchées : chacune ouvre l'élément dont elle parle | Signalé par Toussaint le 02/01/2027 (12:08). Application fermée, l'écran de démarrage remplaçait l'écran de la notification par l'accueil : le lien est maintenant gardé puis ouvert après l'accueil, avant le guide et la page d'ouverture de l'équipe. L'offre du jour montre l'article annoncé. Retours, stock bas, article retiré, nouveau client et une seule nouveauté ouvrent l'élément lui-même ; vérification de boutique, bannière, suspension et invitation ont un écran. Notifications déjà reçues corrigées dans la liste. Un test vérifie que chaque lien envoyé a son écran. | Oui |
| B117 | Marques à leur largeur, page Marques comme le site, logos de paiement, bande verte en haut de l'accueil | Demandé par Toussaint le 02/01/2027 (13:13), maquettes MQ-A et MQ-6 choisies à 13:25. Application : sur l'accueil, chaque marque prend la largeur de son logo ou de son nom et passe à la ligne, deux lignes et douze marques au plus, celles qui ont le plus d'articles d'abord (`BrandWrap`, aussi dans les catégories, sans limite de lignes) ; page Marques avec recherche, marques populaires et nombre d'articles, liste de A à Z par lettre (`BrandsPage`, mêmes règles que le site) ; bande verte fixe sous l'heure et les icônes du téléphone. Site : logos officiels Orange Money et Moov Money avec leur nom dans le pied de page (`PaymentLogo`). | Oui |
| B118 | Articles selon les goûts, application et site | Demandé par Toussaint le 02/01/2027 (14:35), choix à 14:39 : goûts gardés dans le compte, site compris, mélange 5 / 3 / 2, sans maquette. Points par catégorie, marque et niveau de prix (article ouvert 1, catégorie 2, recherche 3, favori 4, panier 5, achat 6), moitié chaque semaine, effacés après 6 mois sans geste ; la liste des articles ouverts n'est pas gardée. Sur 10 articles : 5 des catégories aimées, 3 de la même grande catégorie, 2 d'ailleurs (ventes, nouveautés, promos) ; article acheté depuis moins de 30 jours ou épuisé à la fin. Effet à partir de 3 points. Un seul calcul, `private.feed`, pour « Pour vous », l'onglet Articles, « Recommandé pour vous » et « Tous les articles » du site ; recherche, filtres et tris inchangés. Sans compte : rien n'est gardé, les articles vus sur l'appareil servent à l'ordre. Ajouts : interrupteur et « Effacer mes goûts » dans le compte, réglage `reco.taste` dans les deux consoles, politique de confidentialité 2027-01-02.2 sans nouvelle acceptation. Départ avec les favoris, paniers et achats des trois derniers mois. | Oui |

### Points ouverts

| # | Question | Bloque |
| --- | --- | --- |
| O2 | Encaissement pour le compte de tiers : confirmation d'un juriste ou de la BCEAO (instruction n° 001-01-2024 sur les services de paiement) | Premier paiement mobile réel |
| O9 | RCCM et IFU de BURKIBUY : saisis à la main par Toussaint dans Paramètres › Identité (B74) ; les textes juridiques ne les reprennent pas d'eux-mêmes | Ouverture au public |
| O11 | CGU de la place de marché : en ligne depuis le 29/12/2026 (B86). Restent la relecture par un juriste (encaissement pour les vendeurs, responsabilité, absence de garantie hors BurkiBuy, délais) et l'ajout du RCCM et de l'IFU | Ouverture au public |

O1 est réglé par B15, O3 par B18, O4 par B19, O5 par B6, O6 par B17, O7 par B22 et B23, O8 par B24, O10 par B30, O12 par B39, O13 par B40, O14 par B43, O15 par B45 et O16 par B46.

## Lots livrés

**Premier déploiement staging le 25/12/2026** (commit da40412) : les 93 migrations et les deux fonctions serveur sont en
place. À partir de là, une migration ne se modifie plus : on en ajoute une nouvelle. Avant ce déploiement, celles de V1 avaient
été corrigées sur place pour retirer les équipes de boutique.

| Lot | Contenu |
| --- | --- |
| V1-A Base des boutiques (25/12/2026) | `20261225090000_boutiques.sql`, test `76`. Ouverture libre, une boutique par compte, nom unique (« BurkiBuy » réservé) ; la boutique de BurkiBuy reçoit les articles existants. Badge : photos dans un stockage privé, lisibles quelques minutes après une ouverture inscrite au journal. Signalements, article retiré non republiable, boutique suspendue (articles hors ligne, remis en ligne à la réouverture). Commission : taux général non réglé au départ, taux propre par boutique, BurkiBuy sans commission. Fermeture (ou suppression du compte) : refusée s'il reste une commande en cours, pièces effacées. Droits `shops.read`, `shops.manage`, `shops.verify`, `shops.commission`, au départ chez l'Administrateur seul |
| Équipe BurkiBuy, base (25/12/2026) | `20261225100000_equipe_burkibuy.sql`, test `77`. Invitation par e-mail (valable 7 jours, réglable), acceptée avec une adresse confirmée ; rôles créés, renommés, désactivés ; règle S1 gardée (on ne donne que des droits que l'on a). Écrans V1-W-Equipe et V1-W-Droits validés le 25/12/2026 à 03:12 |
| V1-B Articles des vendeurs, base (25/12/2026) | `20261225110000_articles_vendeurs.sql`, test `78`. Le vendeur crée, publie, modifie, duplique, archive ses articles, tient son stock et ses photos, et rien d'autre. L'équipe ne modifie pas les articles des vendeurs (réglage pour l'autoriser), mais peut les retirer ; une promotion de BurkiBuy ne touche pas leurs prix |
| V1-D Console Web (25/12/2026) | Menu « Place de marché » : Vendeurs, Signalements, Demandes de badge (maquettes validées le 25/12/2026 à 02:01). La fiche vendeur séparée de la maquette n'existe pas : l'aperçu contient tout et montre les articles en ligne. Paramètres › Place de marché (onglet ajouté sans maquette, composants existants) : ouverture des boutiques, badge, retrait, délai de retour le plus long, commission générale, articles par boutique, photos par article, mots refusés, intervention de l'équipe, signalements, lecture des pièces, durée d'une invitation. La liste Articles ne montre que ceux de BurkiBuy |

**V1-C livré le 25/12/2026** (Android) : carte « Vendez sur BurkiBuy » dans Mon compte, ouverture et réglages de la boutique, Ma
boutique, Mes articles (même fiche que la console, limitée aux articles du vendeur), badge, boutique publique, signalement,
« Vendu par… » sur la fiche article. La liste Articles de la console Android se limite à BurkiBuy.

**Équipe et rôles livré le 25/12/2026** (Web, `20261225150000_equipe_ecrans.sql`) : membres et invitations, inviter, annuler,
renvoyer, changer les rôles, sortir de l'équipe ; rôles créés, renommés, désactivés, et leurs droits. Les droits absents de la
maquette (tarifs, notifications, exports, fabrication) sont montrés à part. La page ne liste plus les clients (page Clients).
Dans l'application, une carte dans Mon compte permet d'accepter ou de refuser une invitation : ajoutée sans maquette, car la
note de V1-W-Equipe la prévoit. **Aucun e-mail d'invitation ne part** tant que l'envoi d'e-mails n'est pas branché.

Demande de fusion Dependabot n° 1 fusionnée le 25/12/2026 après contrôle complet sur le code à jour.

**Console Android de la place de marché livrée le 25/12/2026** (maquettes V1-A validées à 12:37,
`20261225160000_console_android.sql`, test `82`) : groupe « Place de marché » dans le menu Plus avec compteurs, vendeurs, fiche
(commission, retrait d'un article, suspension), signalements regroupés par article et historique, demandes de badge, réglages
(aussi dans Paramètres). Un premier rôle ne se donne plus directement, ni dans l'application ni par la base : il faut une
invitation acceptée (B20). L'invitation s'envoie depuis la console Web ou l'application (B68).
Le délai de livraison court jour et nuit : pas d'heures de livraison (réponse du 25/12/2026 à 12:37). RCCM et IFU plus tard (O9).

**Commandes par vendeur livré le 25/12/2026** (dix maquettes V2 validées à 14:05, `20261225170000_commandes_vendeurs.sql`,
test `83`) : un panier chez plusieurs vendeurs crée une commande par vendeur sous un numéro commun.
- Client : panier et validation par vendeur (livraison ou retrait, un frais par livraison), page de la commande entière,
  annulation d'une seule part, appel du livreur pendant la livraison, paiement mobile en une fois (une capture, un reçu par vendeur).
- Vendeur : commandes dans Ma boutique, confirmer ou refuser, prête, départ, remise (espèces gardées ou mobile money à BurkiBuy),
  client absent, gain après commission. Il voit le numéro du client seulement pour ses commandes.
- Équipe (Android et Web) : vendeur sur chaque commande, filtre « En retard », relancer, confirmer à sa place, annuler une part ;
  « Livraison des vendeurs » (qui livre, exceptions par ville ou par boutique, relances). Les files « à confirmer », « à préparer »,
  la caisse et l'encaissé du tableau de bord ne comptent que ce qui passe par BurkiBuy.
- Relances par `private.watch_seller_orders()`, toutes les dix minutes (pg_cron).
- Une demande de modification reste réservée aux ventes de BurkiBuy ; pour un vendeur, le client écrit à BurkiBuy.
- Taux de commission et livreur sont figés à la commande : un réglage changé ne touche pas les commandes passées.

**Argent des vendeurs livré le 25/12/2026** (onze maquettes V3 validées à 15:29, `20261225180000_argent_vendeurs.sql`, test `84`).
- Un grand livre par boutique, en ajout seul : ventes terminées, commissions, retours, versements, règlements. Le solde se recalcule
  à partir de ses lignes ; une commande rouverte ou un retour remboursé s'y corrige seul. Un retour en cours garde l'argent en attente.
- Vendeur : Mon argent (disponible, en attente, mois, mouvements), demande de versement, pièce d'identité au premier versement (celle
  du badge suffit), Mes versements avec annulation, somme due et capture du règlement, boutique bloquée.
- Équipe (Android et Web) : Versements (à verser, versés, refusés, « Ils vous doivent »), fiche avec l'origine de l'argent, référence
  obligatoire et unique, refus motivé ; réglages « Argent des vendeurs ». Web seulement : Chiffres par boutique, avec export.
- Droit `shops.payouts`, au départ chez l'Administrateur seul. Personne ne traite le versement ou le règlement de sa propre boutique.
- Alerte à l'équipe quand un versement dépasse son délai : `private.watch_payouts()`, toutes les dix minutes (pg_cron).
- Écarts avec les maquettes : « Règlements à vérifier » ajouté dans Versements (il fallait un endroit pour contrôler les captures) ;
  « Même nom que la pièce d'identité » est devenu un rappel avec les boutons Recto et Verso, car seule une personne peut comparer.
- Ouvrir une demande dans la console la réserve une heure : le vendeur ne peut plus l'annuler pendant l'envoi.
- Un vendeur sans article en ligne peut retirer tout son reste, même sous le minimum, pour pouvoir fermer sa boutique.
- Une boutique ne se ferme pas avec de l'argent à recevoir ou une somme due (B46).
- **BurkiBuy n'envoie pas l'argent automatiquement** : l'équipe fait le transfert avec son téléphone et note la référence.

**Site Web client livré le 25/12/2026** (vingt maquettes « WEB-… » validées à 17:48, `20261225200000_site_clients.sql`, test `85`).
- Même adresse et même projet que la console (`apps/admin_web/src/site`) : accueil `/`, console `/console`. Une seule connexion ;
  chacun revient dans son dernier espace. Un client qui ouvre une adresse de la console est renvoyé à l'accueil.
- Accueil, rayons, recherche avec filtres et compteurs, article, marques, boutiques, panier, commande avec ou sans compte, paiement
  avec capture, suivi, retours, favoris, avis, points, adresses, aide.
- Lecture par sept fonctions publiques `site_*` : elles ne rendent que ce qui est en vente dans une boutique ouverte. Prix, stock,
  livraison et codes promo restent calculés par les mêmes fonctions que l'application.
- Réglages « Site des clients » (Paramètres, Place de marché) : sections de l'accueil et leur ordre, bannières, durée des ventes
  flash, prix du raccourci « Moins de », articles par page, lien vers l'application Android.
- « Livré aujourd'hui » devient « Livré en 6 h » quand le délai dépasse minuit : pas de promesse impossible.
- Mesuré avec 4 100 articles : accueil 0,28 s, recherche 0,17 s dans la base.
- Construits dans le même style, sans maquette propre : sous-pages du compte, Suivre ma commande, Aide.
- `noindex` reste posé tant que le site est en essai (B47).
- Pas encore sur le site : dépenser ses points (application Android), écran de gestion des marques.
  La table `brands` existe ; sans marque, le site n'en parle pas.

**« Ma boutique » sur le Web livrée le 25/12/2026** (B51, `apps/admin_web/src/boutique`, `20261225210000_ma_boutique_web.sql`, test `86`).
- Mêmes adresses que dans l'application (`/ma-boutique/…`) : une notification ouvre la bonne page partout. Même compte, dernier espace retrouvé.
- Ouvrir sa boutique, articles (photos, couleurs, tailles, prix par taille, promotion, stock), commandes de la confirmation à la remise,
  argent, versement avec pièce d'identité, somme due et capture, badge, réglages, fermeture.
- Les règles et les droits sont ceux de l'application : mêmes fonctions. La migration ajoute seulement des données d'affichage
  (ventes par article, tri, photos et recherche des commandes, mois au choix) ; les anciens appels d'Android marchent sans changement.
- Pendant la saisie du prix, le vendeur voit la commission et son gain. Une photo qui ne part pas laisse l'article en brouillon.
- Ajouts sans maquette propre, repris de l'application : prix par taille, menu « Autres actions », onglet « Toutes » les commandes.

**Marques et types de produits livrés le 25/12/2026** (B52, `20261225220000_marques_types.sql`, test `87`).

- Console Web « Catalogue › Marques » et Android « Plus › Marques » (`catalog.manage`) : à vérifier d'abord, avec les noms proches ;
  accepter, réunir, refuser, ajouter, cacher. Logo, ordre et suppression sur le Web. Compteur dans le menu.
- Fiche article (vendeur et équipe, Web et Android) : champ « Marque (facultatif) ». Une marque proposée n'est créée que si l'article
  est enregistré ; un nom déjà connu (accents et majuscules mis à part) rend la marque existante.
- 74 types rangés sous les 10 catégories (73 au départ, puis « Consoles et jeux vidéo », B90). Dans la console, chaque type est en retrait sous sa catégorie ; image facultative, sinon celle
  de l'article le plus vendu. Sur le site, un type sans image s'affiche en texte.
- Réglages (Place de marché, Web et Android) : `marketplace.brand_proposals`, `marketplace.brand_auto`, `marketplace.brand_pending_max` (10),
  `site.empty_types`.
- Application : l'accueil et la Boutique montrent les catégories principales, puis leurs types ; la recherche trouve aussi par marque.
- Une promotion sur une catégorie s'applique aussi aux articles de ses types.

**Application, textes de place de marché, livrée le 25/12/2026** (B54, `20261225230000_vendeurs_especes_retour.sql`).

- Textes hérités de la boutique de T-shirts remplacés : présentation au premier lancement, recherche, panier, aide, contact BurkiBuy.
- Une icône propre à chaque catégorie et à chaque type ; la recherche trouve aussi par nom de boutique.
- Avant les premiers articles, l'accueil montre les catégories et l'invitation à ouvrir une boutique.

**Retours des vendeurs et accueil de l'application livrés le 25/12/2026** (B11, B53, B57 à B59, `20261226000000_retours_vendeurs.sql`,
test `88`). Maquettes V-Retour…, C-Retour…, A-Retour…, B-Retours, B-M-Retour, W-Retours et APP-… validées à 22:45.

- Le vendeur répond dans les 48 h (application et « Ma boutique » Web) : il accepte et dit comment rendre l'article, ou refuse avec un
  motif. Rappel 12 h avant la fin ; sans réponse, BurkiBuy décide (`private.watch_returns`, toutes les 10 minutes).
- Refus : le client peut contester avec un texte et une photo. BurkiBuy tranche avec un motif envoyé aux deux.
- Accord : article reçu (remis en stock ou non), puis argent rendu par celui qui l'a encaissé : le vendeur payé en espèces (B45),
  sinon BurkiBuy, avec la référence de la transaction. « Article abîmé » renvoie la décision à BurkiBuy.
- Le numéro du client n'est montré au vendeur qu'après l'accord. Les photos sont privées : client, vendeur de la commande, équipe.
- Demandes ouvertes avant ce lot : 48 h à partir de la mise en ligne. Les anciennes versions de l'application marchent toujours.
- Application : accueil, page des catégories, page des boutiques et liste des marques. Sections de l'accueil et leur ordre réglables
  dans la console Web (`app.home_sections`) ; « Meilleures ventes », « Nouveautés », « Vus récemment » et « Points » sont prêtes, coupées.
- Réglages des retours (Place de marché, Web et Android) : `returns.seller_hours`, `returns.remind_hours`, `returns.contest_days`,
  `returns.client_pays`.

Conditions d'utilisation, version 2026-12-26 : « si votre retour est accepté, le transport de l'article rendu est à votre charge »
(B58, phrase approuvée le 26/12/2026 à 01:48). La ligne sur l'article défectueux disait l'inverse : « frais de retour » y est retiré,
le nouvel envoi reste à la charge de la boutique. À faire relire avec le reste (O11).

**E-mails restés en attente, corrigé le 26/12/2026** (migration 20261226400000, test 91).

- La base cherchait `http_post` de pg_net dans `extensions` au lieu de `net` : aucun réveil, erreur ignorée. Même effet
  attendu sur les notifications push, corrigé pour les deux.
- `admin-mailer` et `push-sender` échouaient (500) après chaque envoi, sur la réponse vide des fonctions « done ».

**Invitations de l'équipe dans l'application le 26/12/2026** (B68, migration 20261226300000).

- Compteurs par rôle retirés du haut de « Équipe et rôles », comme sur la maquette ; chaque ligne montre les rôles de la personne.
- E-mail d'invitation automatique depuis le 27/12/2026 (B71) ; WhatsApp et la copie du message restent proposés.

**Choix et caractéristiques selon le type de produit le 27/12/2026** (B72, maquettes V6 validées à 00:15, migration
20261227100000, test 93).

- Base : table `category_attributes` (modèle d'un type ; à défaut, celui de sa catégorie), colonnes `products.choices`,
  `products.features`, `product_variants.options` et `label`, `order_item_lines.label`. Fonctions `set_product_choices`,
  `set_product_features`, `category_template`, `admin_save_category_template`, `admin_reset_category_template` ;
  `create_product_full` accepte `choices`, `prices` et `features`.
- `size` et `color_name` restent remplis (valeur du choix couleur ; autres valeurs jointes par « · ») : paniers, commandes,
  retours, impressions et anciennes versions de l'application continuent de marcher. `set_product_options` reste pour elles.
- Application, « Ma boutique » et console : blocs « Choix du client » et « Caractéristiques » des maquettes ; fiche du client
  et feuille du panier avec un choix par ligne, cases avec prix quand le prix change, pastilles pour les couleurs.

**Lot C3 de l'audit le 29/12/2026** (B83, migration 20261229240000, test 98).

- Base : `admin_shop_sheet` (propriétaire, chiffres, ruptures, relevés, historique tiré du journal, des retraits envoyés et
  des règlements), `shop_statement` et `my_shop_statements` (grand livre des boutiques), réglages
  `orders.receipt_reminder`, `orders.receipt_remind_hours` et `orders.receipt_remind_again_hours`, colonnes
  `orders.receipt_reminders` et `receipt_reminded_at`, modèles `order.receipt_reminder` et `shop.statement_ready`, tâche
  pg_cron `burkibuy-place-de-marche` (rappels ; relevés annoncés une fois par boutique et par mois,
  `private.statement_notices`). Déclencheur `products_require_category` au passage à « En ligne » d'une action d'une
  personne (une boutique rouverte remet ses articles sans condition) ; `admin_bulk_products` laisse de côté un article
  sans catégorie. Tests existants : catégorie ajoutée aux articles publiés par les vendeurs.
- Relevé : solde au début du mois, ventes, livraison, commission, espèces reçues par le vendeur, retours, règlements,
  corrections, retraits, solde à la fin du mois (`lib/statement.ts`, `features/shops/statement.dart`, même calcul).
- Web : `ShopSheet` dans le panneau d'une boutique, `StatementList` (console et Ma boutique › Mon argent),
  `lib/statementPdf.ts`. Android : `ShopSheetSection` (`shops/admin/shop_sheet.dart`), relevés dans Mon argent, boutons du
  rappel dans Notifications.

**Lot C4 de l'audit le 29/12/2026** (B84, migration 20261229250000, test 99).

- Base : `admin_marketplace_stats(p_from, p_to)` (lecture avec « Tableaux de bord » ; argent, commission et montants du
  classement seulement avec « Statistiques financières »), `private.cancelled_by_seller` (annulée par le propriétaire de
  la boutique, ou faute de réponse). Ventes des vendeurs et commission tirées du grand livre (`shop_ledger`, commandes et
  retours) ; boutique BurkiBuy : parties livrées ou retirées et payées, articles sans livraison.
- `private.profit_period` ne compte plus que la boutique BurkiBuy pour les ventes, le coût et la marge ; il ajoute
  `commission_fcfa` et `seller_sales_fcfa` ; `profit_fcfa` = commission + ventes à coût connu − coût − dépenses (les frais
  de livraison et les ventes sans prix d'achat sont hors calcul).
- `admin_dashboard` : la série par jour compte tous les paiements (BurkiBuy et vendeurs) dans `cashed_fcfa`, comme
  `admin_stats` ; le chiffre « Encaissé par BurkiBuy » ne change pas.
- Web : `features/stats/marketApi.ts` et `MarketTab.tsx`, calcul du gain en tête de l'onglet, export « Gain de BurkiBuy » ;
  graphique du tableau de bord : maximum en francs, encaissé en jaune, légende « Encaissé (BurkiBuy et vendeurs) » ;
  onglets de Statistiques qui défilent sur petit écran. Android : `data/market_stats.dart`, `presentation/market_view.dart`
  (`MarketView`, `GainCard`), onglets en pastilles sur deux lignes, précision « Encaissé : BurkiBuy et vendeurs ».

**Lot C2 de l'audit le 29/12/2026** (B82, sans migration).

- Web : `navigation.ts` regroupé (`/captures` à part, `CapturesEntry`), `PaymentsHub` réduit au journal et à la caisse,
  Paramètres en liste (`?section=`), `MarketSettingsTab` en une page avec sommaire, `useMarketForm` partagé avec « Site et
  application » (accueils de l'application et du site) ; icônes `shop`, `flag`, `ruler`. Pages Personnalisation et
  Tarification et `lib/features.ts` supprimés ; `pricingApi.ts` gardé (villes de la nouvelle commande).
- Android : `consoleMenuGroups` regroupé, tuiles aux teintes du Repères ; `AdminMarketSettingsPage` réunit place de marché,
  argent et livraison des vendeurs (`/admin/argent-vendeurs` et `/admin/livraison-vendeurs` y renvoient) ; caisse ouverte
  depuis « Encaissements et caisse ». Dossier `personalization`, écran Tarification, crédits 3D et test de parité supprimés ;
  `newAssetId` dans `core/ids.dart`, recadrage dans `profile/presentation/crop_sheet.dart`. Paquets `model_viewer_plus`,
  `webview_flutter`, `file_picker` et `crypto`, polices de l'éditeur et modèles 3D retirés de l'APK (fichiers des polices
  gardés pour le moteur de rendu).

**Lot C1 de l'audit le 29/12/2026** (B81, migration 20261229220000, test 97).

- Base : `orders.payment_reminded_at`, `admin_remind_order_payment` (modèle `order.payment_reminder`), `private.platform_low_stock`
  et `private.for_sellers_fcfa` ; `console_overview`, `admin_dashboard`, `admin_list_orders` (`awaiting`),
  `console_header` (`first_name`) et `admin_get_order` (`can_remind_payment`) complétés.
- Web : composant `LoadError` et filet de `QueryCache` (`lib/loadError.ts`) qui remplace tout message technique et le
  signale par `report_app_error` ; icônes `send`, `hour`, `receipt`, `stock`, `refresh`, `home`, `info`, `warn`.
- Android : `MmTone`, `MmToneIcon` et `MmIcons` (`mm_tone.dart`), `MmErrorState(what:)`, `NotFoundPage` (errorBuilder du
  routeur), `ConsoleDefinitionsPage` (`/admin/definitions`).

**« Terminée » et deux corrections de B79 le 29/12/2026** (B80, migrations 20261229200000 et 20261229210000, test 96).
Trouvées en affichant les consoles pendant l'audit : une partie payée à la commande et pas encore payée rendait
« en retard » vide, et une capture d'une seule partie n'avait pas « cod_enabled » ; dans les deux cas la liste
(commandes, captures) de la console Web ne s'affichait plus. Corrigé côté serveur, et la console Web accepte aussi ces vides.

**Paiement par boutique le 29/12/2026** (B79, migration 20261229100000, test 95).

- Base : `shops.cod_enabled` et `admin_set_shop_cod` ; `orders.pay_first`, `released_at` (la boutique voit la commande
  à partir de là), `received_confirmed_at` ; `confirm_order_received` ; captures rattachées aux parties (`p_parts`) ;
  `private.ledger_free_at` décide quand l'argent est disponible (confirmation, délai de retour ou sans délai).
- Réglages : `payments.cod_default`, `payouts.release_on_confirm`, `returns.no_delay`. Routes `/admin/retraits`,
  `/ma-boutique/retraits` et `/ma-boutique/retrait` ; les anciennes adresses « versement » redirigent.
- Tests 83, 84, 86, 88 et 89 : paiement à la livraison allumé pour les boutiques qu'ils créent (sinon payées d'abord).

**Bouton des e-mails aux clients le 27/12/2026** (B73, migration 20261227200000, test 94). Réglages
`client_email.button_url` et `client_email.button_label` ; `admin-mailer` prend le texte renvoyé par `client_email_claim`.
L'activation des e-mails de suivi (`client_email.enabled`) attend l'accord de Toussaint.

**Audit de l'application corrigé le 26/12/2026** (B63 à B67, migration 20261226200000).

- Panier : le même article ajouté deux fois augmente la quantité au lieu de créer une deuxième ligne (site et application).
- Ordre des listes : `supabase-dart` trie du plus grand au plus petit par défaut ; `ascending: true` est obligatoire sur les listes ordonnées.
- Réseau coupé : deux nouvelles tentatives, puis « Pas de connexion » et « Réessayer », jamais de message technique.
- Accueil de l'équipe : « À confirmer, boutique BurkiBuy » et « À confirmer par les vendeurs » sont comptés séparément.
- Réglage « Messages WhatsApp » retiré des préférences du client tant qu'aucun fournisseur n'envoie ces messages.
- Non traités : e-mails (compte Brevo) et notifications sur le téléphone (compte Firebase) ; contrôle fait dans un navigateur, pas sur un téléphone.

**Fiche article complétée le 26/12/2026** (B61, B62, migration 20261226100000). La fonction `product_sales_counts` cachait
toujours les articles sous 10 ventes, quel que soit le réglage : corrigé. La livraison du jour passe sur la photo des cartes.

**Articles de l'ancien burkibuy.com repris le 26/12/2026** (B60, `scripts/seed/burkibuy`, workflow `reprise-boutiques`, sans doublon si on le relance).

- Corrigé : « Ordinateur SONY 2000 » devient « Ordinateur portable HP 2000 » (photo et fichier d'origine), « 126 Gb » devient 128 Go,
  accents, stock du tee-shirt (3 000) ramené à 25. Atiéké vendu en 1 kg seulement : les prix des 2 et 5 kg manquent.
- iPhone, sac et tee-shirt : dessin « Photo à venir » en attendant les photos.
- Conditions des vendeurs : acceptées pour FS SHOP par son propriétaire le 26/12/2026 à 01:03. Vendeurs sans article non repris.

**Articles ajoutés à FS SHOP le 30/12/2026** (B89, `scripts/seed/burkibuy/complement.json`, workflow `reprise-boutiques` avec la liste
`complement`, sans doublon si on le relance tant que les noms ne changent pas).

Le catalogue de l'application charge 500 articles au plus : à revoir avant cette limite.

## Corrections

- 25/12/2026 : console Web, compteur illisible (blanc sur blanc) sur l'entrée active du menu, dû aux couleurs de B0.
- 25/12/2026 : point manquant après « BurkiBuy » rétabli (CGU, e-mails d'invitation et de mot de passe), perdu au
  renommage de « MON MOOD. » (B0).

## Suite

1. Services (DEMARRAGE_SERVICES.md) : Supabase et clé Android branchés le 25/12/2026, premier APK staging publié le même
   jour ; console en ligne sur https://burkibuy.com/app/ depuis le 25/12/2026 (2c302fa ; le compte FTP ouvre directement
   sur `app`, donc dossier `/`) ; restent Brevo et Firebase.
2. Lot V1, vendeurs : maquettes validées le 25/12/2026 à 02:01, V1-W-Equipe et V1-W-Droits à 03:12 :
   https://claude.ai/artifact/3mZ9P2c7hNuhszjgxJMvpM
3. Site Web (B22, B23) : maquettes WEB-Connexion, WEB-Accueil, WEB-MenuSelonProfil, WEB-MaBoutique, WEB-Console,
   WEB-M-Connexion et WEB-M-Accueil dans le même tableau, corrigées le 25/12/2026 à 03:13 et validées à 09:59. Seuls les textes de la page de connexion existante
   ont été changés.
4. Lots place de marché : V1 vendeurs et droits par boutique, puis fiche article par type de produit, sous-commandes,
   argent, côté client, textes juridiques ; puis lancement.

**Lot C5 de l'audit le 29/12/2026** (B85, pas de migration).

- Web : `--v3-nav` dans `styles/console.css` et bloc « Lot C5 » en fin de fichier ; `Pill` remplace `mm-badge`, `ec-pill`,
  `fi-chip` et `pc-badge` dans la console ; `dateTimeShort` (`ui/format.ts`). Toutes les pages du menu mesurées à 390, 1 024
  et 1 366 px : aucun débordement, aucun texte coupé sans info-bulle, aucun contraste sous 4,5 pour 1.
- Android : `mmConsoleDark` (`mm_tone.dart`), `MmStatusPill` avec icône facultative (`MmTonePill`, `StatusBadge`,
  `StaffStatusBadge` et `SuspendedBadge` s'appuient dessus), `staffStatusKind`, `mmDateTimeShort`, libellés sous le chiffre
  dans `OrderCounter` et `KpiCard`.
