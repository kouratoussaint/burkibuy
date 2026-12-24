# Analyse de la console et propositions (16/12/2026)

Demande : « Analyse profondément la console, il me semble qu'il manque beaucoup de fonctionnalités. Je veux aussi que le maximum d'options soit paramétrable et non figées. » ; « Les champs description et partout où on peut saisir beaucoup de texte doivent pouvoir interpréter les balises de gras, italique, etc. »

Méthode : relecture du code de la console Web (`apps/admin_web`), de la console Android (`apps/mobile/lib/features/*/admin*`), des fonctions serveur (`supabase/migrations`) et des réglages (`app_settings`). Rien n'est développé : chaque point est une proposition à valider (maquettes d'abord, D22).

## 1. Ce que la console sait déjà faire

Commandes (étapes, message au client, actions groupées, captures, encaissements, reçus PDF), livraisons et tournée, retours, clients (fiche, profil d'achat, blocage), articles (couleurs, tailles, prix par taille, photos par couleur), stock par article, avis (masquer), accueil et bannières, notifications (canaux, modèles), équipe et rôles, statistiques et rapport, exports Excel et PDF, paramètres (numérotation, livraison, retrait, villes, frais, WhatsApp).

## 2. Fonctionnalités manquantes

### Priorité 1 (usage quotidien d'une boutique au Burkina Faso)

| # | Manque | Constat | Proposition |
| --- | --- | --- | --- |
| C1 | Créer une commande pour un client | Aucune fonction serveur ni écran : une vente reçue par WhatsApp, par téléphone ou en boutique ne peut pas être saisie | « Nouvelle commande » (Web et Android) : client existant ou nouveau (nom, WhatsApp), articles, couleur, taille, quantité, livraison ou retrait, encaissement immédiat facultatif ; même transaction serveur que la commande client (stock réservé) |
| C2 | Modifier une commande | Seules l'étape et la livraison changent ; on ne peut ni ajouter, ni retirer, ni changer une taille, ni corriger un prix | Modification tant que la commande n'est pas expédiée : lignes, quantités, frais de livraison, remise ; écart de stock et de total recalculés ; client prévenu ; tout est journalisé |
| C3 | Remise et codes promo | Promotion seulement article par article, une à la fois | (a) Promotion groupée : une remise (montant ou %) sur plusieurs articles ou une catégorie, avec dates ; (b) codes promo (montant ou %, minimum d'achat, nombre d'usages, dates) ; (c) remise manuelle sur une commande (C2) |
| C4 | Remise d'argent des livreurs et caisse | Les livreurs encaissent à la livraison, mais rien ne rapproche ce qu'ils ont encaissé de ce qu'ils ont remis | « Remises de caisse » : par livreur et par caissier, montant encaissé, remis, écart ; clôture de journée signée |
| C5 | Messages aux clients | Les notifications ne partent que sur un événement de commande | Envoi d'une annonce (nouveautés, promotion) : à tous, aux clients fidèles, à ceux qui ont mis un article en favori ; push et centre de notifications ; limite d'envois par semaine réglable |
| C6 | Actions groupées sur les articles | Un article à la fois | Sélection multiple : publier, repasser en brouillon, archiver, changer de catégorie, appliquer une promotion ; « Dupliquer un article » |
| C7 | Journal des opérations | Le serveur journalise (table `audit_logs`), mais aucun écran ne le montre | « Journal » (administrateur) : qui a fait quoi, quand, filtres par personne, commande, article |

### Priorité 2

| # | Manque | Proposition |
| --- | --- | --- |
| C8 | Prix d'achat et marge | Prix d'achat par article (visible avec la permission finances) ; marge dans les statistiques et le rapport |
| C9 | Dépenses | Saisie simple (loyer, transport, emballage…) par catégorie ; bénéfice dans le rapport |
| C10 | Fournisseurs et réceptions | Fournisseur et coût sur une réception de stock ; historique des achats |
| C11 | Réponse aux avis | La boutique répond publiquement à un avis |
| C12 | Textes juridiques modifiables | Les conditions de vente, la confidentialité et la suppression de compte sont figées dans l'application (générées à la construction) : il faut une nouvelle version pour les changer. Les rendre modifiables dans la console, avec numéro de version (le client accepte la nouvelle version, déjà en place) |
| C13 | Impression | Bons de préparation et étiquettes de livraison, à l'unité ou en lot (non repris de W3 faute de modèle) |
| C14 | Notes internes sur un client | Remarque visible de l'équipe seulement (préférences, incidents) |

### Priorité 3

Fidélité (points ou remise après N commandes), parrainage, ventes en lot (2 achetés = remise), cartes cadeaux, liste d'attente de précommande.

## 3. Valeurs figées à rendre réglables

| Valeur actuelle | Où | Réglage proposé | Écran |
| --- | --- | --- | --- |
| Retour sous 7 jours | Serveur (`create_return_request`) et plusieurs textes de l’application | `returns.window_days` ; textes calculés | Paramètres › Commandes |
| Garanties de l'accueil (« Payé à la livraison », « Retour 7 jours », « Livré en 48 h ») | Code de l'application | `home.guarantees` : 3 lignes (icône, texte), masquables | Accueil et bannières |
| Paiement, retours, achat protégé sur la fiche | Code de l'application | `product.reassurance` : lignes modifiables | Paramètres › Boutique en ligne |
| Remise affichée en pourcentage | Code (cartes, fiche, panier) | `shop.discount_display` : montant / pourcentage | Paramètres › Boutique en ligne |
| « N vendus » à partir de 10 | Code (cartes) | `shop.sales_badge_min` + affichage cartes / fiche | Paramètres › Boutique en ligne |
| Quantité jusqu'à 999 | Fiche et panier | Limite au stock + `orders.max_qty_per_item` | Paramètres › Commandes |
| Texte du partage | Code | `share.message` (repères {nom}, {prix}, {lien}) + `share.base_url` | Paramètres › Boutique en ligne |
| Délais de livraison par ville (`delivery.lead_hours`) | Réglage existant, **aucun écran pour le modifier** | Écran dédié | Paramètres › Livraison |
| Messages rapides (`orders.quick_messages`) | Réglage existant, **aucun écran pour le modifier** | Liste modifiable | Paramètres › Textes et messages |
| Tailles proposées (S à XXXXL) | Code de la fiche article | `catalog.sizes` : liste ordonnée | Paramètres › Catalogue |
| Teintes proposées pour les couleurs | Code (sélecteur Android) | `catalog.color_palette` | Paramètres › Catalogue |
| « Fidèle » à partir de 2 commandes | Serveur et statistiques | `customers.loyal_min_orders` | Paramètres › Clients |
| « À relancer » après 60 jours | Serveur et statistiques | `customers.relaunch_days` | Paramètres › Clients |
| Seuils du rapport (évolution 10 %, annulations 10 %) | Règles du rapport (Web et Android) | `stats.report_thresholds` | Statistiques › Réglages |
| Identité sur les reçus (RCCM, IFU, adresse absents) | Code des reçus | `shop.identity` : nom, adresse, RCCM, IFU, téléphone, mention de bas de reçu | Paramètres › Boutique |
| Conservation des captures (12 mois) | Serveur | Laisser figé : engagement des textes juridiques (D36) | — |
| Essais « Retrouver ma commande » (5 par heure) | Serveur | Laisser figé : protection | — |

Les écrans Web et Android de la console font les mêmes réglages. Les réglages existants qui manquent sur le Web (FAQ, guides des tailles, paiement mobile) y sont ajoutés.

## 4. Texte enrichi (proposition, maquette TX-W-Editeur)

- **Mise en forme** : gras, italique, souligné, listes à puces et numérotées, intertitres, liens. Pas de couleurs ni de tailles de police (la charte reste celle de la boutique).
- **Stockage** : Markdown, qui reste lisible sans mise en forme (notifications push, SMS, WhatsApp, exports Excel).
- **Saisie** : barre d'outils + raccourcis (Ctrl B, Ctrl I) sur le Web ; barre d'outils au-dessus du clavier sur Android. Le texte collé garde le gras et l'italique, le reste est nettoyé.
- **Affichage** : même rendu dans l'application, les deux consoles et les PDF.
- **Sécurité** : aucun HTML ni script interprété ; liens en https seulement.
- **Champs** : description des articles et des catégories, réponses de la FAQ, sous-titre des bannières, textes juridiques (C12), message au client (étape de commande), modèles de notifications (texte long dans l'application ; texte brut pour le push).
- **Existant** : les textes déjà saisis s'affichent tels quels.

## 5. Ordre proposé

1. **Lot F1** (maquettes FP faites) : partage avec photo et lien, quantité limitée au stock, taille grisée, « N vendus » sur la fiche, cœur déplacé, remise en montant avant le nom, réglages d'affichage.
2. **Lot F2** : réglages figés de la partie 3 + écrans manquants (délais de livraison, messages rapides, FAQ, guides et paiement mobile sur le Web).
3. **Lot F3** : texte enrichi.
4. **Lot C** : C1 (créer une commande) et C2 (modifier une commande), puis C3 (remises et codes promo), C4 (caisse et livreurs), C6, C7, C5.
5. **Priorité 2** ensuite, selon vos choix.
