# Proposition : priorité 2 de l'analyse de la console (17/12/2026)

Source : `ANALYSE_CONSOLE_2026-12-16.md` §2 « Priorité 2 » (C8 à C14), « selon vos choix » (D76). Accord pour lancer : « Vasy » (17/12/2026, 14:58).

Statut : **validée le 17/12/2026 à 15:27 : « tout validé »** (décision D99) : les sept points dans l'ordre P2-A, P2-B, P2-C, P2-D ; Q2 prix d'achat par article avec prix par taille facultatif ; Q3 bénéfice sur les commandes terminées ; Q4 coût moyen pondéré ; Q5 catégories de dépenses proposées ; Q6 client prévenu de la réponse à son avis ; Q7 case « correction mineure, sans nouvelle acceptation » ; Q8 imprimante de bureau A4 (2 bons ou 4 étiquettes par page). Maquettes P2-A sur le canevas, à valider avant le code (D22).

---

## 1. Ce qui existe déjà (rien n'est inventé)

- **Stock** : un stock par article (D73), avec un journal des mouvements (réception, inventaire, commande, retour), mais **sans coût ni fournisseur**.
- **Statistiques** : commandé, encaissé, panier moyen, rapport par règles fixes. **Aucune marge ni aucun bénéfice**, faute de prix d'achat et de dépenses.
- **Avis** : note et commentaire du client, masquables par l'équipe ; **aucune réponse** de la boutique.
- **Notes** : notes internes sur une **commande** (table `order_notes`), **pas sur un client**.
- **Textes juridiques** : écrits dans le dépôt (`docs/legal`), copiés dans l'application à la construction. Les changer demande une nouvelle APK. L'acceptation d'une nouvelle version par le client est déjà en place (lot 9.3).
- **Impression** : reçus PDF (D66) et exports PDF des listes (D65). **Ni bons de préparation ni étiquettes**.
- **Permissions** : « Statistiques », « Statistiques financières » (`stats.finance`), « Stock », « Clients », etc.

## 2. Les sept propositions

### C8 — Prix d'achat et marge
- **Fiche article** (Web et Android) : « Prix d'achat » de l'article, et par taille si le prix de vente change selon la taille (même logique que le prix par taille). Visible et modifiable seulement avec « Statistiques financières ».
- **Coût gardé sur chaque ligne de commande** au moment de la vente : une hausse du prix d'achat ne change pas la marge des ventes passées.
- **Statistiques** : marge brute (montant et %) par période, par article et par catégorie ; « Articles les plus rentables » ; dans le Rapport, une ligne « Marge brute » et une règle « marge en baisse de plus de N points ».
- Article sans prix d'achat : signalé « coût inconnu » et exclu du calcul de la marge, sans être compté à zéro.

### C9 — Dépenses
- **Pilotage › Dépenses** (Web et Android) : date, montant, catégorie, moyen (espèces, Orange Money, Moov Money, virement), note, justificatif photo facultatif.
- **Catégories modifiables**, avec une liste de départ : Loyer, Transport et livraison, Emballage, Publicité, Salaires, Électricité et Internet, Autre.
- **Bénéfice** dans les statistiques et le rapport : ventes terminées − coût des articles vendus − dépenses de la période.
- **Nouvelle permission** « Dépenses », donnée à Administrateur et Gérant(e). Chaque dépense va au journal des opérations ; une dépense annulée reste visible, barrée, avec un motif.
- Exports Excel et PDF.

### C10 — Fournisseurs et réceptions
- **Fournisseurs** : nom, téléphone ou WhatsApp, ville, note.
- **Réception de stock** : fournisseur, quantité, **coût unitaire**, numéro de facture ou de bon (facultatif), photo de la facture (facultative).
- **Le prix d'achat de l'article (C8) se met à jour** à chaque réception, selon votre choix en Q4.
- **Historique des achats** : par fournisseur, par article, par période, avec le total acheté et un export.

### C11 — Réponse aux avis
- **Console › Avis** : « Répondre » sous un avis ; une réponse par avis, modifiable ou supprimable ; 500 caractères.
- **Application** : la réponse s'affiche sous l'avis, « Réponse de MON MOOD. · date ».
- Le client est prévenu (« La boutique a répondu à votre avis »), notification et e-mail selon ses choix.
- Avis masqué : sa réponse est masquée aussi.

### C12 — Textes juridiques modifiables
- **Administration › Textes juridiques** : CGU, confidentialité et suppression de compte, avec l'éditeur de texte enrichi (D78) et un aperçu.
- **Brouillon, puis « Publier une nouvelle version »** (date de version). Pour les CGU et la confidentialité, l'application demande au client d'accepter la nouvelle version à sa prochaine ouverture (déjà en place). Publier une correction mineure sans nouvelle acceptation : voir Q7.
- **Historique des versions** consultable ; chaque publication va au journal.
- Les pages publiques de la console (`/cgu`, `/confidentialite`, `/suppression-compte`) montrent la version publiée.
- Permission : Administrateur seulement.

### C13 — Impression : bons de préparation et étiquettes
- **Bon de préparation** : numéro, date, client, articles (couleur, taille, quantité), note du client, mode de remise, case « préparé par ».
- **Étiquette de livraison** : numéro en grand, client, WhatsApp, ville et quartier, repère, reste à encaisser, livreur.
- **À l'unité** depuis la fiche commande, **en lot** depuis la liste des commandes (sélection ou « toutes les commandes à préparer »).
- Fichier PDF, à imprimer ou à partager. Le format dépend de votre imprimante : voir Q8.

### C14 — Notes internes sur un client
- **Fiche client** (Web et Android) : « Notes de l'équipe » avec auteur et date (préférences, incidents, arrangements) ; 500 caractères par note.
- Visibles avec « Clients », **jamais par le client** ; modifiables ou supprimables par leur auteur ou un administrateur ; dans le journal.
- Un repère « Note » sur la commande d'un client qui a des notes, pour que la personne qui prépare la voie.

## 3. Découpage proposé

| Lot | Contenu | Pourquoi dans cet ordre |
| --- | --- | --- |
| **P2-A** | C14 notes client + C11 réponse aux avis | Rapide, utile tout de suite, sans décision financière |
| **P2-B** | C8 prix d'achat et marge + C10 fournisseurs et réceptions + C9 dépenses | Ensemble, ils donnent le **bénéfice** ; C10 alimente C8 |
| **P2-C** | C13 impression | Dépend de votre imprimante (Q8) |
| **P2-D** | C12 textes juridiques modifiables | Règle aussi la version de la confidentialité laissée en attente (D97) |

## 4. Questions à trancher

- **Q1** — Gardez-vous les sept points, et dans l'ordre P2-A, P2-B, P2-C, P2-D ? Vous pouvez en retirer ou changer l'ordre.
- **Q2 (C8)** — Prix d'achat : (a) par article, avec un prix par taille facultatif (proposé) ; (b) par article seulement.
- **Q3 (C8, C9)** — Bénéfice calculé sur : (a) les commandes **terminées** de la période, livrées ou retirées et payées (proposé) ; (b) l'**encaissé** de la période.
- **Q4 (C10)** — Prix d'achat après une réception : (a) **coût moyen pondéré** du stock (proposé, méthode comptable courante) ; (b) **dernier coût** de réception.
- **Q5 (C9)** — La liste des catégories de dépenses vous convient-elle ? À compléter ou corriger.
- **Q6 (C11)** — Prévenir le client quand la boutique répond à son avis : oui (proposé) ou non ?
- **Q7 (C12)** — Corrections mineures (une faute, une adresse) : (a) toujours une nouvelle version avec nouvelle acceptation ; (b) case « correction mineure, sans nouvelle acceptation » (proposé, gardée dans l'historique).
- **Q8 (C13)** — Quelle imprimante avez-vous ou prévoyez-vous ? (a) imprimante de bureau A4 (proposé par défaut : 2 bons ou 4 étiquettes par page) ; (b) imprimante thermique à tickets 58 ou 80 mm (donnez le modèle) ; (c) imprimante d'étiquettes (donnez le format). Je n'invente pas le matériel.

## 5. Ensuite

Après vos réponses : maquettes du lot P2-A (fiche client avec notes ; avis avec réponse, côté console et côté application), à valider, puis le code et la livraison avec l'APK. Les lots suivants suivent le même chemin.
