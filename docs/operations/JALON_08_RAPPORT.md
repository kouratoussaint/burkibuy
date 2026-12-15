# Rapport du jalon 8 — Paramètres, livraison, encaissement, clients, tableau de bord

Date : 15/12/2026 · Lots 8.1 à 8.6 · Plan et règles détaillées : `JALON_08_PLAN.md`

## Statut

**Développé, fusionné, déployé sur staging ; démonstration sur appareil à faire.**
Critère du jalon : « une commande menée jusqu'à « Clôturée » ; un rapport qui distingue montant commandé et montant
encaissé ». Il est couvert de bout en bout par le test `28_cloture_jalon8` (commande livrée, encaissée en deux fois,
clôturée automatiquement, tableau de bord et rapport vérifiés à chaque étape) et par le scénario de démonstration
ci-dessous.

Ce jalon adapte à la boutique (D20) le jalon 8 « Production, livraison et encaissement » du rapport de phase 1 et
reprend les parties « clients » et « tableaux de bord » de l'ancien jalon 7. La production (tâches, paquet de
production, contrôle qualité) reste en pause avec la personnalisation.

## Livré

| Lot | Contenu |
| --- | --- |
| 8.1 | Écran **Paramètres** (Android et Web, settings.manage : super admin) : livraison et retrait proposés ou non, lieu de retrait, frais de livraison par ville et frais par défaut sans grille tarifaire, numéro WhatsApp de la boutique, annulation par le client (M6), format du numéro de commande (M8). Contrôles côté serveur, réglages journalisés |
| 8.2 | **Livraisons** : un manager confie la commande à un livreur pour une date ; le livreur voit « Mes livraisons », appelle ou écrit au client, part, livre avec une note, ou signale un échec avec un motif et une nouvelle date ; une livraison confiée n'est menée que par son livreur ; date prévue visible du client |
| 8.3 | **Encaissements** : saisie du paiement reçu (espèces, mobile money, autre ; référence facultative), plusieurs encaissements possibles sans dépasser le reste à payer, saisie protégée contre les doubles envois ; reçu numéroté REC-000001 notifié au client ; reste à payer visible du client ; annulation avec motif par un manager ; clôture automatique d'une commande livrée ou retirée entièrement payée (rouverte si un encaissement est annulé) ; journal « Paiements » |
| 8.4 | **Clients** : liste (recherche par nom, e-mail, WhatsApp ou numéro de commande ; tris), fiche (coordonnées, chiffres, adresses, historique des commandes), lien « Fiche client » depuis une commande ; suspension et réactivation par un manager, désormais effectives (un compte suspendu ne commande plus et ne publie plus d'avis) |
| 8.5 | **Tableau de bord** (Android et Web) : à traiter maintenant (chaque case ouvre les commandes filtrées), chiffres de la période, montants commandé et encaissé, panier moyen, reste à encaisser, remis non soldé, commandes par jour, meilleures ventes, stock en alerte, définition de chaque indicateur ; montants réservés aux indicateurs financiers. L'admin Web s'ouvre sur le tableau de bord |
| 8.6 | **Rapport « commandé / encaissé » par commande** exportable en CSV depuis le tableau de bord Web (une ligne par commande de la période : total, commandé, encaissé, reste à payer ; ligne de totaux ; ouvrable dans Excel) ; test de bout en bout ; ce rapport |

Migrations du jalon (6 fichiers, toutes déployées sur staging) : `20261215300000_parametres`,
`20261215320000_livraisons`, `20261215340000_encaissements`, `20261215360000_clients`,
`20261215380000_tableau_de_bord`, `20261215400000_rapport_encaissements`.

## Qui fait quoi (rôles validés, inchangés)

| Action | Rôles |
| --- | --- |
| Paramètres | Super admin (settings.manage) |
| Confier une livraison, choisir la date | Manager (orders.manage) |
| Mener une livraison | Le livreur (rôle « Responsable livraison ») à qui elle est confiée, ou un manager |
| Encaisser | Manager, caissier, livreur (payments.record ; livreur ajouté le 15/12/2026, décision P2) |
| Annuler un encaissement | Manager (payments.void) |
| Consulter les clients | Manager, designer, production, livreur, caissier (customers.read) |
| Suspendre un client | Manager (customers.manage) |
| Tableau de bord | Tout rôle avec stats.read ou orders.read |
| Montants du tableau de bord, export CSV | Manager, caissier (stats.finance) |
| Stock en alerte | Manager, production (stock.read) |

Le super administrateur a toutes les permissions.

## Définitions des indicateurs

Affichées sous le tableau de bord, identiques sur Android, sur le Web et dans la base.

| Indicateur | Définition |
| --- | --- |
| Commandes passées | Commandes créées sur la période, annulées comprises |
| Remises | Parmi elles, celles livrées, retirées ou clôturées |
| Montant commandé | Total des commandes de la période non annulées |
| Montant encaissé | Encaissements non annulés reçus sur la période, quelle que soit la date de la commande |
| Panier moyen | Montant commandé ÷ commandes non annulées |
| Reste à encaisser | Aujourd'hui, pour toutes les commandes non annulées : total moins encaissé |
| Remis non soldé | Aujourd'hui, commandes livrées ou retirées pas encore entièrement payées |
| Meilleures ventes | Quantités des commandes non annulées de la période, par article |
| Nouveaux clients / acheteurs | Comptes clients créés sur la période / clients ayant passé une commande non annulée |
| Stock en alerte | Variantes dont le disponible (physique − réservé) est au seuil ou en dessous (règle S5) |

Les jours sont ceux de Ouagadougou. Montant commandé et montant encaissé ne sont pas censés être égaux sur une même
période : une commande de lundi peut être payée jeudi.

## Scénario de démonstration (APK staging, un téléphone client + l'admin Web ou Android)

Préparation (compte super admin) :

1. Utilisateurs & Rôles : donner le rôle **Responsable livraison** à un compte et le rôle **Caissier** à un autre
   (ou garder le compte super admin pour tout).
2. Paramètres : activer la **livraison**, saisir les frais pour votre ville (ex. Ouagadougou 1 000) et le **lieu de
   retrait** → Enregistrer.

Client, sur le téléphone :

3. Commander 2 articles (par exemple des T-shirts de test), mode **Livraison** : les frais de la ville s'ajoutent.
   Le suivi indique « Reçue ».

Manager ou super admin :

4. Tableau de bord : « À confirmer : 1 » → toucher la case → la commande → **Confirmer la commande**, puis
   **Passer à « En préparation »**.
5. Fiche de la commande → Livraison : choisir le livreur et la date → le livreur reçoit « La commande … vous est
   confiée ». Le client voit la date prévue.

Livreur :

6. Livraisons → Mes livraisons : la commande, le reste à encaisser, les boutons Appeler et WhatsApp →
   **Partir en livraison** → **Livrée** avec une note. Depuis le 15/12, le livreur peut aussi **Encaisser** sur place.

Caissier (ou manager) :

7. Fiche de la commande → Paiements → **Encaisser** : saisir un acompte en Orange Money avec une référence → reçu
   REC-… ; le client est prévenu et voit « Reste à payer ».
8. Tableau de bord : le montant encaissé est inférieur au montant commandé ; « Remis non soldé » montre le reste.
9. **Encaisser** le reste en espèces : la commande passe seule à **« Clôturée »**.
10. Tableau de bord : remise 1, encaissé = commandé, reste à encaisser 0. Sur le Web : **Exporter les commandes
    (CSV)** → ouvrir dans Excel : la commande, son montant commandé, encaissé, reste à payer, et les totaux.

Client et manager :

11. Client : suivi « Clôturée », deux reçus, rien à payer.
12. Manager : Clients → le client → chiffres, adresses, historique ; Paiements → journal du jour ;
    facultatif : annuler un encaissement avec un motif (la commande se rouvre), puis l'encaisser à nouveau.

## Commandes

| Usage | Commande |
| --- | --- |
| Tests base | `su postgres -c "PGHOST=/var/run/postgresql bash scripts/db-test-local.sh"` |
| Tests Android | `flutter analyze && flutter test` (dans `apps/mobile`) |
| Tests Web | `pnpm typecheck && pnpm lint && pnpm test && pnpm build` (dans `apps/admin_web`) |
| Jetons de design | `node scripts/generate-tokens.mjs` après chaque formatage, `--check` avant commit |
| Migrations staging / APK | `git push origin HEAD:deploy/staging` / `git push origin HEAD:build/apk-staging` |

## Variables d'environnement

Aucune nouvelle. Aucune nouvelle dépendance.

## Tests à la clôture

| Suite | Résultat |
| --- | --- |
| Base (pgTAP) | 604 / 604 (28 fichiers, dont 6 nouveaux : 23 à 28) |
| Android | 260 / 260, analyse sans remarque |
| Admin Web | 90 / 90, typecheck, lint et build propres |
| CI GitHub | ci-db, ci-mobile, ci-web, security au vert sur main |

Couverts par les tests de la base : contrôles des paramètres, frais par ville, livraison réservée à son livreur,
encaissement plafonné et idempotent, reçus, annulation et réouverture, clôture automatique, indicateurs des clients,
suspension effective et journalisée, montants et stock masqués selon les permissions, définitions des indicateurs
(jours, annulées, encaissements d'autres jours), rapport par commande.

## Incidents

Aucun incident de CI ou de déploiement pendant le jalon. Corrections faites avant livraison : un déclencheur de
contrôle de compte lisait une colonne absente de la table des commandes (corrigé avant fusion) ; affichage du tableau
de bord Android resserré après capture d'écran (cases sur deux colonnes, séparateurs clairs, ligne de base du
graphique).

## Décisions prises à la clôture (15/12/2026)

| # | Question | Réponse | Mise en œuvre |
| --- | --- | --- | --- |
| P1 | Moyens de paiement | « Détailler mobile money » | Espèces, Orange Money, Moov Money, autre ; « Mobile money » reste lisible pour les encaissements déjà saisis (migration `20261215420000_suppression_compte`) |
| P2 | Les livreurs encaissent-ils ? | « Oui, ils encaissent » | Permission payments.record ajoutée au rôle Responsable livraison ; l'annulation reste au manager |
| C1 | Effet de la suspension | « Oui, c'est bien » | Inchangé : plus de commande ni d'avis, commandes en cours inchangées |

Restent provisoires : M6 (annulation par le client) et M8 (format du numéro), réglables dans Paramètres.

## Limites connues

- **Production, contrôle qualité, paquet de production** : en pause avec la personnalisation (code conservé, masqué).
- **Statistiques & Rapports** (module séparé) : non fait ; le tableau de bord et l'export CSV couvrent le besoin du
  jalon.
- **Export CSV** : sur l'admin Web seulement.
- **Canaux push, WhatsApp, SMS, e-mail** : rien ne part tant que les fournisseurs ne sont pas branchés (fichier
  Firebase, fournisseurs WhatsApp et SMS, clé Brevo) ; les notifications in-app fonctionnent.
- **Démonstration sur appareil** des jalons 6, 7 et 8, et mesures de l'Itel : à faire.

## Suite

Jalon 9 du rapport de phase 1 : pilote et lancement. Plan : `JALON_09_PLAN.md`. Lot 9.1 (audit de sécurité automatisé) fait le 15/12/2026.
