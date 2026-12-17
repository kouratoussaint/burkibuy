# Proposition : e-mails aux clients (17/12/2026)

Demande d'origine : réponse Q-A1 du 17/12/2026 (D91) : « E-mails aux clients : oui, dans un lot à part après la fidélité ».

Statut : **validée le 17/12/2026 à 13:26 avec les réponses ci-dessous** (décision D96). Maquettes EC sur le canevas de design, à valider avant le code (D22).

Réponses : Q1 liste proposée, chaque e-mail réglable dans la console ; Q2 Promotions coupées par défaut ; Q3 champ « E-mail (facultatif) » (invité et commande saisie) ; Q4 bouton « Ouvrir l'application » ; Q5 e-mails de compte par Brevo, en français, avec le logo ; Q6 offre Brevo gratuite ; Q7 reçu PDF joint.

---

## 1. Ce qui existe déjà (rien n'est inventé)

- **Notifications aux clients** : 23 modèles (18 Commandes, 5 Promotions), dans l'application (cloche) et sur le téléphone. Le client les coupe par catégorie dans Profil › Notifications.
- **Envoi d'e-mails** : Brevo (clé `BREVO_API_KEY`), file d'attente avec 5 essais, fonction `admin-mailer`. Aujourd'hui, seule l'équipe reçoit des e-mails.
- **Modèles modifiables** (ME2, D92) : objet, texte mis en forme, balises `{{…}}`, logo officiel, pied de page, aperçu, envoi d'essai, journal des opérations.
- **Adresses e-mail connues** : seulement les clients **avec un compte**. Un invité (D51) et un client créé par l'équipe (C1, D79) n'ont qu'un numéro WhatsApp.
- **Politique de confidentialité** : elle prévoit Brevo comme prestataire et l'envoi de notifications liées aux commandes. Elle ne prévoit pas encore d'e-mails promotionnels.

## 2. Ce qui est proposé

### 2.1 Les e-mails envoyés au client

Chaque e-mail reprend un événement qui existe déjà. Il n'y a aucun nouvel événement métier.

| Catégorie | E-mail | Déclencheur (existant) | Proposé par défaut |
| --- | --- | --- | --- |
| Commandes | Commande reçue (avec le tableau des articles et le total) | `order.received` | ✔ |
| Commandes | Commande confirmée | `order.approved` | ✔ |
| Commandes | Commande modifiée par la boutique (nouveau total) | `order.updated` | ✔ |
| Commandes | Prête au retrait / En livraison | `order.ready_for_pickup`, `order.out_for_delivery` | ✔ |
| Commandes | Livrée / Retirée (avec « Donnez votre avis ») | `order.delivered`, `order.collected` | ✔ |
| Commandes | Livraison à reprogrammer | `order.delivery_failed` | ✔ |
| Commandes | Commande annulée (avec le motif) | `order.cancelled` | ✔ |
| Commandes | Paiement reçu (montant, reçu ; **reçu PDF en pièce jointe**, D66) | `order.payment_received` | ✔ |
| Commandes | Capture de paiement refusée (motif) | `payment.proof_rejected` | ✔ |
| Commandes | Réponse à une demande de retour ; modification acceptée ou refusée | `return.decided`, `order.change_*` | ✔ |
| Promotions | Points gagnés, points qui vont expirer | `loyalty.earned`, `loyalty.expiring` | ✔ |
| Promotions | Article de retour en stock, baisse de prix | `alert.back_in_stock`, `alert.price_drop` | ✔ |
| Promotions | Annonces de la boutique (C5) | `promo.announcement` | ✔ |

Restent **sans e-mail** (notification seulement), parce qu'ils n'apportent rien par e-mail : « Vérification en cours », « En préparation », « Prête » et « Correction demandée » (étapes de fabrication, personnalisation en pause).

Chaque e-mail peut être activé ou coupé dans la console, comme pour les e-mails à l'administrateur.

### 2.2 Qui reçoit quoi : le choix du client

- Dans Profil › Notifications, une nouvelle ligne « **Par e-mail** » par catégorie (Commandes, Promotions), à côté de « Sur le téléphone ».
- Commandes : activé par défaut. Ces e-mails sont liés au contrat.
- Promotions : **désactivé par défaut**. Le client l'active lui-même (case proposée à la création du compte). Voir Q2.
- Chaque e-mail promotionnel a un lien « **Ne plus recevoir ces e-mails** ». Il fonctionne sans connexion : un lien signé coupe les e-mails Promotions, puis une page de confirmation s'affiche. Les e-mails de commande disent « Vous recevez cet e-mail parce que vous avez passé une commande ».
- Adresse non confirmée : rien n'est envoyé.

### 2.3 Les modèles, dans la console

- Paramètres › **E-mails aux clients** (Web : onglet ; Android : section), permission « Paramètres ».
- Même éditeur que ME2 : objet, texte, balises (Client, Commande, Paiement, Boutique, Fidélité, Article), aperçu, « Revenir au texte d'origine », envoi d'essai à une adresse de l'équipe.
- Un réglage général : envoi des e-mails aux clients **activé ou coupé** (coupé au déploiement, jusqu'à votre essai).
- Même mise en page que les e-mails à l'administrateur (logo officiel, couleurs de la charte), avec un **pied de page client** distinct (boutique, WhatsApp, lien de désabonnement s'il y a lieu).
- Ton par défaut : vouvoiement, court, signé « L'équipe MON MOOD. ».

### 2.4 Suivi dans la console

- Fiche client : « E-mails envoyés » (date, objet, état : envoyé, échec, désabonné).
- Fiche commande : e-mails envoyés pour cette commande.

### 2.5 Sécurité et règles

- Aucune clé dans les applications : l'envoi se fait par une fonction serveur, avec la clé en secret GitHub (comme aujourd'hui).
- Les valeurs insérées (nom du client, avis) ne mettent rien en forme et ne créent pas de lien (comme ME2).
- Le lien de désabonnement est signé et à usage limité au client concerné ; il ne donne accès à rien d'autre.
- Mise à jour de la politique de confidentialité : finalité « e-mails promotionnels, avec votre accord » et désabonnement.

## 3. Risques signalés

- **Quota Brevo** : l'offre gratuite de Brevo envoie 300 e-mails par jour, partagés entre les e-mails à l'administrateur et ceux aux clients. Une annonce à tous les clients peut dépasser ce quota. Proposition : les e-mails de commande passent toujours en premier, et les annonces sont étalées sur plusieurs jours si besoin, avec un compteur dans la console. Voir Q6.
- **Mention « Sent with Brevo »** : sur l'offre gratuite, Brevo ajoute son logo en bas des e-mails. On ne peut pas l'enlever.
- **Délivrabilité** : sans domaine authentifié dans Brevo (SPF, DKIM, DMARC sur le domaine d'expédition), les e-mails risquent d'arriver dans les indésirables. C'est un réglage à faire chez Brevo et chez l'hébergeur du domaine ; je fournirai la marche à suivre.
- **Bouton dans l'e-mail** : une adresse web ne peut pas encore ouvrir l'application à la bonne commande (lien d'application non publié, D75). Voir Q4.

## 4. Questions à trancher

- **Q1** — La liste du 2.1 vous convient-elle (à ajouter ou à retirer) ?
- **Q2** — E-mails Promotions : désactivés par défaut, le client les active (proposé) ; ou activés par défaut avec désabonnement ?
- **Q3** — Clients sans compte : (a) pas d'e-mail (proposé pour ce lot) ; (b) champ « E-mail (facultatif) » à la validation d'une commande invitée et dans la commande saisie par l'équipe (C1).
- **Q4** — Bouton des e-mails : (a) « Ouvrir l'application » vers le Play Store (D75) ; (b) aucun bouton, avec « Retrouvez votre commande dans l'application MON MOOD. » (proposé tant que l'application n'est pas publiée).
- **Q5** — E-mails de compte envoyés aujourd'hui par Supabase (confirmation d'adresse, mot de passe oublié) : les faire partir aussi par Brevo, en français, avec le logo ? Cela demande une **clé SMTP Brevo** (différente de la clé API) en secret GitHub `BREVO_SMTP_KEY`.
- **Q6** — Quelle offre Brevo utilisez-vous (gratuite à 300 e-mails par jour, ou payante) ?
- **Q7** — Reçu PDF en pièce jointe de l'e-mail « Paiement reçu » : oui (proposé) ou non ?

## 5. Ensuite

Après vos réponses : maquettes (Web : Paramètres › E-mails aux clients et aperçu d'un e-mail client ; Android : la même section, Profil › Notifications avec « Par e-mail », page de désabonnement ; plus le champ e-mail si Q3 = b), à valider, puis le code (serveur, Web, Android) et la livraison avec l'APK.
