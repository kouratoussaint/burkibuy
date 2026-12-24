# Proposition : e-mails modifiables et programme de fidélité (17/12/2026)

Demande : « configurer le contenu des mails depuis la console, y intégrer le logo, ajouter des balises qui récupèrent les infos du client, de la commande et de la boutique » ; « un système de récompense pour chaque commande […] points attribués automatiquement selon 2 critères configurables (nombre de commandes, montant de commande ou les deux) […] réductions pouvant aller jusqu'à 100 % du prix d'un article […] seulement lorsqu'une commande est allée jusqu'au bout ».

Statut : **validée le 17/12/2026 à 10:05 avec les réponses ci-dessous** (décisions D89 à D91). Maquettes ME2 et FI sur le canevas de design, à valider avant le code (D22).

Réponses : Q-B1 valeur fixe (1 point = 10 FCFA) par défaut, paliers au choix dans la console ; Q-B2 1 point / 1 000 FCFA et 5 points par commande, réglables (bonus à 0) ; Q-B3 non cumulable avec un code promo ; Q-B4 expiration 12 mois, réglable ; Q-B5 pas de rattrapage ; Q-A1 e-mails aux clients oui, lot à part.

---

## Partie A — Modèles d'e-mails modifiables (lot ME2)

### A1. Ce qui change

Aujourd'hui, le texte de chacun des 14 e-mails est écrit dans le serveur. Il devient un **modèle par action** : objet et texte modifiables dans la console, avec des balises remplacées au moment de l'envoi.

### A2. Mise en page commune (la même pour tous les e-mails)

- **En-tête** : le logo officiel MON MOOD., sur fond blanc (le fichier `logo-fond-blanc.png` du 13/12, copié tel quel, sans retouche), puis un filet orange.
- **Corps** : le texte du modèle, avec la mise en forme déjà utilisée dans la console (gras, italique, souligné, listes, intertitres, liens, D78).
- **Bouton** « Ouvrir dans la console », que l'on peut afficher ou masquer pour chaque modèle.
- **Pied de page** modifiable. Par défaut : nom, téléphone et adresse de la boutique (Paramètres › Identité), puis « E-mail automatique ».
- **Logo** : il est hébergé à côté de la console (fasosoft.com). Certaines messageries masquent les images tant qu'on n'a pas cliqué sur « Afficher les images ». Le nom « MON MOOD. » reste écrit en texte à côté du logo, pour que l'en-tête reste lisible dans ce cas.
- **Couleurs** : celles de la charte (orange #FF7A00, encre #111827). Elles ne sont pas modifiables, pour ne pas toucher à l'identité visuelle.

### A3. Les balises

On les insère avec un menu « + Insérer une information ». La liste est classée par famille, et on n'y voit que les balises utiles pour l'action en cours. Une balise sans valeur (par exemple un client sans e-mail) est remplacée par « — ».

| Famille | Balises (exemples de résultat) |
| --- | --- |
| **Client** | `{{client.nom}}` Ouédraogo · `{{client.prenom}}` Awa · `{{client.nom_complet}}` Ouédraogo Awa · `{{client.whatsapp}}` +226 70 00 00 01 · `{{client.email}}` · `{{client.ville}}` · `{{client.nb_commandes}}` 4 · `{{client.depense_totale}}` 86 500 FCFA · `{{client.type}}` Compte / Invité / Fiche boutique · `{{client.points}}` 320 (après la partie B) |
| **Commande** | `{{commande.numero}}` MM-000131 · `{{commande.date}}` 17/12/2026 09:41 · `{{commande.etape}}` Confirmée · `{{commande.etape_precedente}}` · `{{commande.canal}}` Application / WhatsApp / Téléphone / En boutique · `{{commande.mode}}` Livraison / Retrait · `{{commande.adresse}}` Ouagadougou, Gounghin, près de la pharmacie · `{{commande.articles}}` (tableau : article, couleur, taille, quantité, prix) · `{{commande.nb_articles}}` · `{{commande.sous_total}}` · `{{commande.livraison}}` · `{{commande.remise}}` · `{{commande.code_promo}}` · `{{commande.points_utilises}}` · `{{commande.total}}` · `{{commande.paye}}` · `{{commande.reste_a_payer}}` · `{{commande.note}}` · `{{commande.lien}}` |
| **Paiement** | `{{paiement.montant}}` · `{{paiement.moyen}}` Espèces / Orange Money / Moov Money · `{{paiement.reference}}` · `{{paiement.recu}}` (numéro de reçu) · `{{paiement.motif_annulation}}` |
| **Boutique** | `{{boutique.nom}}` · `{{boutique.telephone}}` · `{{boutique.whatsapp}}` · `{{boutique.adresse}}` · `{{boutique.ville}}` · `{{boutique.rccm}}` · `{{boutique.ifu}}` · `{{boutique.lien_application}}` (lien Play Store, D75) |
| **Action** | `{{action.auteur}}` (membre de l'équipe) · `{{action.date}}` · `{{action.motif}}` (annulation, modification) |
| **Propres à certaines actions** | Avis : `{{avis.note}}` `{{avis.commentaire}}` `{{avis.article}}` · Retour : `{{retour.motif}}` `{{retour.souhait}}` `{{retour.precisions}}` · Stock : `{{stock.article}}` `{{stock.disponible}}` `{{stock.seuil}}` · Remise d'espèces : `{{caisse.membre}}` `{{caisse.montant}}` `{{caisse.reste_detenu}}` · Code promo : `{{promo.code}}` `{{promo.remise}}` · Fidélité (partie B) : `{{fidelite.points_gagnes}}` `{{fidelite.solde}}` |

Contrôles faits par le serveur à l'enregistrement :
- une balise inconnue, ou qui n'a pas de sens pour cette action, est refusée avec un message clair (ex. « {{avis.note}} n'existe pas pour Paiement enregistré ») ;
- l'objet fait 150 caractères au plus et le texte 5 000.

### A4. L'écran (console Web et console Android)

Paramètres › E-mails à l'administrateur reçoit un nouvel onglet **« Modèles »** :
- **Liste** des 14 actions, avec une pastille « Modifié » ou « Par défaut » ;
- **Éditeur** :
  - objet, puis texte avec la barre de mise en forme et le menu « + Insérer une information » ;
  - un **aperçu** à côté, rempli avec la dernière vraie commande de la boutique (ou un exemple fictif s'il n'y en a pas) ;
  - « Envoyer ce modèle en test » ;
  - « Revenir au texte d'origine » ;
- **Pied de page commun** et case « Bouton vers la console ».

Sur Android, l'aperçu s'affiche sous l'éditeur, et non à côté.

### A5. Garde-fous

- Le texte d'origine (celui d'aujourd'hui) reste enregistré : on peut toujours y revenir.
- Chaque modification de modèle est notée dans le Journal des opérations (C7).
- Les e-mails déjà en file gardent leur texte. Un changement de modèle vaut pour les e-mails suivants.

### A6. Question

- **Q-A1.** Ces modèles concernent les e-mails envoyés **à l'administrateur**. Voulez-vous aussi des e-mails **aux clients** (confirmation de commande, commande expédiée, points gagnés) ? Seuls les clients qui ont un compte avec e-mail les recevraient, car les invités n'ont souvent que leur WhatsApp. Le même éditeur et les mêmes balises serviraient. *Proposition : oui, plus tard, dans un lot à part après la fidélité.*

---

## Partie B — Programme de fidélité (lot FI)

### B1. Principe

Chaque commande **allée jusqu'au bout** rapporte des points. Les points se dépensent à une commande suivante, en réduction sur **un article**, jusqu'à **100 % de son prix** (article offert).

### B2. Quand une commande compte-t-elle ?

- Elle compte quand elle atteint **« Livrée »** (livraison) ou **« Retirée »** (retrait) **et** qu'elle est **entièrement payée**. Si le paiement arrive après la remise, les points sont crédités au paiement.
- Elle ne compte pas si elle est annulée, si la livraison a échoué sans nouvelle livraison, ou si elle est retournée.
- **Retour accepté après coup** (sous le délai de retour, D77) : les points de cette commande sont retirés au prorata des articles retournés. Si le client les a déjà dépensés, son solde peut devenir négatif ; il se remplit avec ses prochaines commandes.
- Les commandes saisies par l'équipe (C1) comptent comme les autres.

### B3. Gagner des points : 2 critères, réglables, cumulables

Console › Paramètres › Fidélité. On active l'un, l'autre ou les deux.

| Critère | Réglage | Exemple |
| --- | --- | --- |
| **1. Montant de la commande** | X points par tranche de Y FCFA d'articles payés (hors livraison, après remise, code promo et points utilisés). Montant minimum pour gagner des points (facultatif) | 1 point par 1 000 FCFA, dès 5 000 FCFA → commande de 27 500 FCFA = **27 points** |
| **2. Nombre de commandes** | Points fixes par commande (facultatif) **et/ou** bonus à chaque N-ième commande terminée | 5 points par commande + **bonus de 50 points** à la 5e, 10e, 15e… commande |
| **Combinaison** | Les points des deux critères s'additionnent | 5e commande de 27 500 FCFA = 27 + 5 + 50 = **82 points** |

*Proposition de valeurs de départ* (à modifier avant l'ouverture) : 1 point par 1 000 FCFA, 5 points par commande, 50 points de bonus toutes les 5 commandes.

### B4. Dépenser les points : réductions sur un article

Deux façons de faire. **Je recommande la 1**, plus simple à comprendre pour les clients :

**Option 1 — Paliers (recommandée).** La boutique règle jusqu'à 5 paliers :

| Points | Récompense (exemple) |
| --- | --- |
| 100 | −10 % sur un article |
| 250 | −25 % sur un article |
| 500 | −50 % sur un article |
| 1 000 | **Article offert** (−100 %) |

À la validation de commande (écran VC), le client touche **« Utiliser mes points »**, choisit le palier puis l'article concerné. Le pourcentage s'applique au prix d'une unité de cet article. Un plafond en FCFA par palier est possible (ex. « article offert jusqu'à 10 000 FCFA »), pour que le palier 100 % ne serve pas surtout aux articles les plus chers.

**Option 2 — Valeur fixe du point.** 1 point = Z FCFA (ex. 10 FCFA). Le client choisit combien de points utiliser, dans la limite du prix d'un article : 100 % au maximum.

Règles communes :
- **une récompense par commande** ;
- elle couvre **un article**, jamais la livraison ;
- **cumul avec un code promo** : réglable (*proposition : non, pour éviter un article offert en plus d'une remise*) ;
- les points sont **retirés à la validation** et **rendus si la commande est annulée** avant la remise.

### B5. Expiration et rattachement

- **Expiration** réglable. *Proposition : les points expirent 12 mois après avoir été gagnés.* Le client est prévenu 30 jours avant ; « 0 » veut dire sans expiration.
- **À qui vont les points :**
  - **Compte client** : les points sont visibles dans l'application.
  - **Invité** (commande sans compte, D51) : les points sont gardés sur sa session. Ils restent s'il crée son compte (même session, D52). En revanche, il ne peut **les dépenser qu'avec un compte**, et l'application l'invite à en créer un.
  - **Fiche créée par la boutique** (C1, client sans application) : les points s'accumulent sur sa fiche. L'équipe peut les utiliser pour lui sur une commande saisie (C1) ou modifiée (C2).

### B6. Ce que voit le client (application)

- **Profil › « Mes points »** : solde, valeur, prochain palier (« Encore 80 points pour −50 % »), historique (gagnés, utilisés, expirés, retirés), « Comment gagner des points ».
- **Fiche article et validation de commande** : « Cette commande vous rapportera environ N points ».
- **Validation de commande** : bloc « Utiliser mes points », avec les paliers accessibles et ceux encore bloqués.
- **Suivi de commande** : « +N points » quand la commande est terminée, ou « Points en attente » avant.
- **Notification** (catégorie Promotions) : « Vous avez gagné N points » et « Vos N points expirent dans 30 jours ».
- **Accueil** : un petit encart « Vous avez N points », seulement si le solde dépasse le premier palier.

### B7. Ce que voit l'équipe (consoles Web et Android)

- **Paramètres › Fidélité** :
  - activer ou désactiver le programme ;
  - les 2 critères ;
  - les paliers (ou la valeur du point) et les plafonds ;
  - l'expiration ;
  - le cumul avec un code promo ;
  - un **simulateur** : « commande de 27 500 FCFA, 5e commande → 82 points ».
- **Fiche client** : solde, historique, **ajustement manuel** (+ ou −, motif obligatoire, permission « Clients », noté dans le journal).
- **Fiche commande** : points gagnés ou en attente, points utilisés et récompense appliquée.
- **Commande saisie (C1) et modification (C2)** : « Utiliser les points du client ».
- **Statistiques** : points distribués, utilisés et expirés, remises accordées en FCFA, et **solde total en circulation** (ce que la boutique « doit » en réductions).
- **E-mails à l'administrateur** : 2 nouvelles actions, « Récompense utilisée » et « Ajustement de points ».

### B8. Serveur (sécurité)

- Les points sont tenus dans un **journal** (`loyalty_ledger`) : une ligne par mouvement (gagné, utilisé, rendu, expiré, retiré, ajusté). Le solde est la somme. Aucune modification directe n'est possible.
- Les points sont crédités par le serveur au passage de la commande à « Livrée » ou « Retirée » (avec contrôle du paiement complet). Ils ne peuvent pas l'être deux fois pour la même commande.
- La récompense est contrôlée par le serveur à la validation (solde suffisant, palier existant, article présent dans la commande, plafond respecté), dans la même transaction que la commande (`place_order`).
- Accès protégés par RLS : chacun ne voit que ses points, l'équipe avec la permission « Clients ». Tests pgTAP sur chaque règle.

### B9. Questions à trancher

- **Q-B1.** Utiliser les points : **Option 1 (paliers)** ou **Option 2 (valeur fixe du point)** ?
- **Q-B2.** Valeurs de départ proposées (1 pt / 1 000 FCFA, 5 pts par commande, bonus de 50 toutes les 5 commandes ; paliers 100 / 250 / 500 / 1 000) : d'accord, ou d'autres chiffres ?
- **Q-B3.** Points cumulables avec un code promo : non (proposé) ou oui ?
- **Q-B4.** Expiration après 12 mois (proposé), une autre durée, ou jamais ?
- **Q-B5.** Points gagnés aussi par les commandes passées **avant** l'ouverture du programme (rattrapage) : non (proposé) ou oui ?

---

## Ordre proposé

1. **Maquettes** :
   - ME2 : liste des modèles, éditeur avec aperçu, e-mail reçu avec le logo (Web et Android) ;
   - FI : réglages Fidélité avec le simulateur, « Mes points », bloc « Utiliser mes points » à la validation, fiche client, statistiques.
2. Code **ME2** (plus court), puis **FI**.
3. Livraison de chaque lot sur l'environnement de test, avec l'APK.
