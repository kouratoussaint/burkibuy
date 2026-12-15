# Rapport du jalon 6 — Tarification et commandes

Date : 15/12/2026 · Lots 6.1 à 6.8 · Plan, règles de calcul et réglages : `JALON_06_PLAN.md` ·
Notifications : `docs/architecture/NOTIFICATIONS.md`.

## Statut

**Développé, fusionné, déployé sur staging ; démonstration sur appareil à faire.**
Critère du rapport de phase 1 : commande de bout en bout avec un prix calculé par le serveur et reproductible ; une
validation rejouée après une coupure ne crée aucun doublon. Les deux sont couverts par les tests de la base (fichiers
12 et 14) et par le scénario de démonstration ci-dessous.

**Tarifs fictifs.** La seule grille livrée est une grille d'essai, en brouillon, signalée partout où un prix s'affiche
(client, panier, commande, admin). Aucune vente réelle avant de la remplacer par les tarifs de l'atelier (A6).

## Livré

| Lot | Contenu |
| --- | --- |
| 6.1 | Grilles tarifaires versionnées : brouillon, publication (pricing.publish), une seule active, figée une fois publiée ; 8 types de règles ; écrans Tarification Android et Web ; grille d'essai |
| 6.2 | Devis serveur `compute_quote` : prix de base, surface (mesure M2), forfait de zone, suppléments selon le contenu (M4), préparation par technique, palier de remise, minimum ; devis figés et datés (M5), recalcul identique avec leur grille ; prix estimé dans l'aperçu |
| 6.3 | Panier : création enregistrée ou modèle (D12), répartition par tailles (M3), technique par zone (M1), prix recalculé à chaque affichage |
| 6.4 | Tunnel de commande : livraison ou retrait (A8), frais par ville, `place_order` en une transaction et idempotent, total affiché vérifié, numéro de commande (M8 provisoire), Mes commandes |
| 6.5 | Suivi client : frise, historique, annulation (M6 provisoire), demande de modification avec proposition d'une nouvelle version chiffrée |
| 6.6 | Notifications in-app (modèles modifiables, alertes d'équipe, cloche en direct, écran ADM-14) ; push, WhatsApp, SMS et e-mail préparés en file d'envoi (M10) ; « Contacter l'atelier » sur WhatsApp (M11) |
| 6.7 | Module Commandes de l'administration (Android et Web) : liste, fiche, transitions contrôlées par le serveur, décisions sur les demandes, notes internes |
| 6.8 | Ce rapport et le scénario de démonstration |

Migrations : `20261215020000_tarification` → `20261215140000_admin_commandes` (7 fichiers), toutes déployées sur staging.

## Décisions et réponses du jalon

| # | Sujet | Réponse | Mise en œuvre |
| --- | --- | --- | --- |
| D16 | Modèles 3D lourds | Avertissement au-delà de 175 000 triangles | Lot 5.5 |
| D17 | Questions de tarification encore ouvertes | Réglages, valeurs provisoires signalées | M1 à M5 ci-dessous |
| D18 / A8 | Livraison | « Livraison ou retrait au choix ; frais configurables par ville » | Règles « livraison » par ville, frais par défaut pour les autres villes et « Autre localité » |
| D19 / M10 | Canaux de notification | « Oui, tout » | In-app actif ; push, WhatsApp, SMS, e-mail en attente de leurs fournisseurs |
| M11 | Bouton « Contacter » | +22667402044 | Réglage `support.whatsapp_e164` |

## Réglages provisoires (à confirmer par l'atelier)

| # | Question | Valeur livrée | Où la changer |
| --- | --- | --- | --- |
| A6 | Tarifs réels | Grille d'essai fictive (base 3 000, surface 1,5 FCFA/cm², zone 500, image 300, préparations, −5 % dès 10, −10 % dès 50, minimum 2 000, livraison 1 000) | Tarification : nouvelle version, puis publication |
| M1 | Qui choisit la technique | Le client, parmi celles de la zone ; la première par défaut | Techniques de chaque zone |
| M2 | Surface facturée | Choisie par chaque règle de surface (zone entière ou boîte englobante) | Règle de surface |
| M3 | Quantité minimale | 1 | `orders.min_quantity` |
| M4 | Prix selon le contenu | Supplément image seulement dans la grille d'essai | Règles « supplément selon le contenu » |
| M5 | Validité d'un devis | 48 h | `pricing.quote_validity_hours` |
| M6 | Annulation par le client | Tant que la commande est « reçue », sans frais | `orders.client_cancel_statuses` |
| — | Demande de modification | Avant la fabrication | `orders.change_request_statuses` |
| M8 | Numéro de commande | MM-000001 (préfixe « MM- », 6 chiffres) | `orders.number_prefix`, `orders.number_digits` |
| — | Lieu de retrait | « Communiqué par l'atelier » | `orders.pickup_place` |

Les réglages `app_settings` se modifient en base (écran Paramètres au jalon 7).

## Scénario de démonstration (APK staging, un téléphone + l'admin Web)

Préparation (admin, compte manager ou super admin) :

1. Administration → Tarification : ouvrir la « Grille d'essai (tarifs fictifs) », ajouter si besoin une règle
   « Livraison » pour une ville (ex. Bobo-Dioulasso, 1 500), puis **Publier**.
2. Vérifier qu'un produit publié a une zone active avec au moins une technique (Administration → Personnalisation).

Client :

3. Boutique → produit → Personnaliser : ajouter une image ou un texte → Aperçu : le **prix estimé** s'affiche (bandeau
   « tarifs fictifs »), le changer avec la quantité.
4. **Ajouter au panier** (une version est enregistrée) ; ajouter aussi un modèle avec « Commander ».
5. Panier : répartir les tailles, changer la technique d'une zone : le prix est recalculé par le serveur.
6. Commander → Livraison → adresse → **Valider**. Test de coupure : activer le mode avion, valider (erreur réseau),
   désactiver le mode avion, valider de nouveau : **une seule commande** (même clé de commande).
7. Onglet Commandes → la commande : frise, historique, montant ; « Contacter l'atelier » ouvre WhatsApp.
8. Demander une modification (message seul, ou nouvelle version enregistrée de la création : l'écart de prix s'affiche).
9. Cloche de l'accueil : « Commande reçue ».

Équipe (admin Web ou Android) :

10. Notifications : « Nouvelle commande », « Demande de modification ».
11. Commandes → la commande : refuser la demande avec un motif (le client est prévenu) ou l'accepter (montant
    recalculé) ; ajouter une note interne ; « Valider la commande » est inactif (revue humaine : jalon 7) ;
    annuler avec un motif si nécessaire (le client voit le motif).

## Commandes

| Usage | Commande |
| --- | --- |
| Tests base | `su postgres -c "PGHOST=/var/run/postgresql bash scripts/db-test-local.sh"` |
| Tests Android | `flutter analyze && flutter test` (dans `apps/mobile`) |
| Tests Web | `pnpm typecheck && pnpm lint && pnpm test && pnpm build` (dans `apps/admin_web`) |
| Migrations staging / APK | `git push origin HEAD:deploy/staging` / `git push origin HEAD:build/apk-staging` |

## Variables d'environnement

Aucune nouvelle. Nouvelle dépendance Android : `url_launcher` (bouton WhatsApp). Les expéditeurs push, WhatsApp, SMS et
e-mail demanderont leurs secrets côté serveur uniquement (`NOTIFICATIONS.md`).

## Tests à la clôture

| Suite | Résultat |
| --- | --- |
| Base (pgTAP) | 402 / 402 (17 fichiers, dont 7 nouveaux : 11 à 17) |
| Android | 213 / 213, analyse sans remarque |
| Admin Web | 58 / 58, typecheck, lint et build propres |
| CI GitHub | ci-db, ci-mobile, ci-web, security au vert sur main |

Couverts par les tests de la base : accès croisés refusés (panier, commandes, demandes, notifications), écriture directe
interdite (tout passe par des RPC), prix envoyé par l'app ignoré, devis reproductible avec sa grille, rejeu sans
doublon, transitions interdites et étapes système refusées, validation impossible sans revue humaine, verrou optimiste.

## Incidents

| Incident | Correction |
| --- | --- |
| CI mobile en échec « Jetons à jour » (lots 5.7 et 6.2) | Jetons régénérés après chaque formatage, vérifiés avant commit |
| CI mobile en échec sur la fusion du lot 6.1 | Test des modules admin mis à jour |
| Numéros de commande dépendant de l'ordre des tests | Séquence remise à 1 au début de chaque fichier de test |
| Construction de l'APK refusée par Maven Central (429, trop de requêtes) | Relance ; aucune modification du code |
| CI mobile en échec « Formatage » (lot 6.7) | Fichier reformaté |
| Commit du lot 6.3 fait directement sur main | Branche créée après coup pour la traçabilité ; CI verte |

## Limites connues

- **Revue humaine et contrôle technique : jalon 7.** Une commande reste « reçue » ; l'équipe peut l'annuler, refuser ou
  accepter une demande de modification, pas la valider.
- **Réservation du stock** à la confirmation (S2) : avec la validation, au jalon 7.
- **Canaux push, WhatsApp, SMS, e-mail** : activables mais rien ne part tant que le fournisseur n'est pas branché
  (fichier Firebase, fournisseurs WhatsApp et SMS, clé Brevo).
- **Écran Paramètres** (lieu de retrait, numéro WhatsApp, modes de remise, réglages provisoires) : jalon 7 ; en attendant,
  ces valeurs se changent en base.
- **Nouveau logo** demandé le 15/12/2026 : fichier non reçu ; il sera intégré partout, icône comprise, dès réception.
- **Démonstration sur appareil** et mesures de l'Itel : à faire.

## Suite

Jalon 7 — Administration (rapport de phase 1 §9) : contrôle technique automatique, revue humaine (validation des
commandes, réservation du stock), clients, tableaux de bord avec définitions des indicateurs, écran Paramètres.
Le lot 6.7 en a déjà posé la gestion des commandes (liste, fiche, transitions pilotées par le serveur).
Démonstration attendue : une même commande traitée en partie sur Android, en partie sur le Web.
