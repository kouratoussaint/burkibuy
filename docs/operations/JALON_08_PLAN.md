# Jalon 8 — Paramètres, livraison, encaissement, clients, tableau de bord : plan

Proposé au rapport de clôture du jalon 7 (15/12/2026), lancé sur « continue ». Adapté à la boutique (D20) : la
production (tâches, paquet, contrôle qualité) reste en pause avec la personnalisation.

## Lots

| Lot | Contenu |
| --- | --- |
| 8.1 | Écran Paramètres (Android et Web, settings.manage) : livraison et retrait proposés, lieu de retrait, frais de livraison par ville et frais par défaut sans grille tarifaire, numéro WhatsApp de la boutique, annulation par le client (M6), format du numéro de commande (M8) |
| 8.2 | Livraisons : affectation d'un livreur, liste du livreur, remise avec note, échec et reprogrammation |
| 8.3 | Encaissements : paiement à la réception saisi par un rôle autorisé, reçu, solde, annulation tracée |
| 8.4 | Clients : liste, fiche, historique des commandes |
| 8.5 | Tableau de bord et statistiques : commandes, chiffre commandé et encaissé, meilleures ventes, stock en alerte, définition de chaque indicateur |
| 8.6 | Clôture : une commande menée jusqu'à « Clôturée » ; un rapport qui distingue montant commandé et montant encaissé |

## Règles du lot 8.1

- **Frais de livraison** : ville listée dans les paramètres → ses frais ; sinon frais par défaut des paramètres ; sinon
  règle « Livraison » de la grille active (compatibilité D18) ; sinon livraison indisponible pour la ville. Des frais
  fixés dans les paramètres ne sont jamais « tarifs fictifs ».
- **Annulation par le client (M6)** : jamais, tant que « Reçue » (valeur actuelle), ou jusqu'à « Confirmée ».
- **Numéro de commande (M8)** : préfixe (8 caractères au plus) et 4 à 10 chiffres ; les numéros déjà attribués ne
  changent pas.
- Tous les contrôles sont faits par le serveur (`admin_update_settings`) ; au moins un mode de remise reste proposé.

## Règles du lot 8.2

- Un responsable des commandes (orders.manage) confie une commande à livrer à un membre de l'équipe chargé des
  livraisons (deliveries.manage) et fixe la date prévue ; le livreur est prévenu (« Livraison confiée »).
- Le livreur voit ses livraisons (client, téléphone, adresse, montant à encaisser, date) ; il part en livraison, note la
  remise (note facultative) ou l'échec (motif obligatoire, nouvelle date facultative). Il ne peut que reporter la date
  de ses propres livraisons, pas les confier à un autre.
- Une livraison confiée n'est menée que par son livreur ou par un responsable. Le client voit la date prévue.

## Règles du lot 8.3

- Un encaissement est saisi par un rôle qui a `payments.record` (aujourd'hui : responsable et caissier, selon les rôles validés ; les livreurs n'ont pas cette permission). L'annulation demande `payments.void` (responsable) et un motif, conservé.
- Moyens proposés : espèces, mobile money, autre (avec référence facultative). **Hypothèse à confirmer par la boutique.**
- Un encaissement ne peut pas dépasser le reste à payer ; plusieurs encaissements partiels sont possibles. La saisie est idempotente (clé envoyée par l'appareil) : un double appui ne crée pas deux reçus.
- Chaque encaissement reçoit un numéro de reçu `REC-000001` ; le client reçoit une notification « Paiement reçu » et voit ses reçus et le reste à payer dans le suivi.
- Une commande livrée ou retirée passe automatiquement à « Clôturée » quand elle est entièrement payée ; l'annulation d'un encaissement rouvre une commande clôturée.
- Les encaissements ne sont jamais supprimés (annulation tracée, journal d'audit).

## Règles du lot 8.4

- Un client est un compte sans rôle d'équipe. Consultation : `customers.read` (responsable, designer, production, livreur, caissier selon les rôles validés). Suspension et réactivation : `customers.manage` (responsable), avec confirmation ; journalisée.
- Recherche : nom, e-mail, WhatsApp (espaces ignorés) ou numéro de commande. Tris : dernière commande (par défaut), inscription récente, nombre de commandes, montant commandé, nom.
- Indicateurs : commandes (annulées comprises, nombre d'annulées affiché) ; montant commandé = total des commandes non annulées ; montant encaissé = encaissements non annulés ; reste à payer = commandé non encore encaissé.
- Un compte suspendu ne peut plus passer de commande ni publier ou modifier d'avis (« Votre compte est suspendu. Contactez la boutique. ») ; ses commandes en cours ne changent pas.
- Fiche client : coordonnées (appel, WhatsApp), indicateurs, adresses, historique des commandes avec lien vers chaque commande ; lien « Fiche client » depuis la fiche commande.

## Règles du lot 8.5

- Accès : `stats.read` ou `orders.read`. Montants (commandé, encaissé, panier moyen, reste à encaisser, montant des ventes) : `stats.finance` seulement (responsable, caissier). Stock en alerte : `stock.read` seulement.
- Périodes : aujourd'hui, 7 jours (par défaut), 30 jours, mois en cours ; dates libres sur le Web ; un an au plus. Jours comptés à l'heure de Ouagadougou.
- Définitions (affichées sous le tableau de bord) : commandes passées = créées sur la période, annulées comprises ; remises = livrées, retirées ou clôturées ; montant commandé = commandes non annulées ; montant encaissé = encaissements non annulés reçus sur la période ; panier moyen = commandé / commandes non annulées ; reste à encaisser = aujourd'hui, total moins encaissé des commandes non annulées ; remis non soldé = livrées ou retirées pas entièrement payées ; à traiter = commandes par étape à l'instant ; meilleures ventes = quantités des commandes non annulées ; nouveaux clients = comptes sans rôle créés sur la période ; clients acheteurs = clients distincts avec une commande non annulée ; stock en alerte = disponible au seuil ou en dessous (S5).
- Chaque case « À traiter » ouvre la liste des commandes filtrée sur ce statut.

## Avancement

| Lot | État |
| --- | --- |
| Données de test | Fait (15/12/2026, demandé) : 20 T-shirts de démonstration sur staging et écran « Données de test » (voir rapport du jalon 7) |
| 8.1 | Fait (15/12/2026) : écran Paramètres Android et Web ; RPC `admin_get_settings` / `admin_update_settings` avec contrôles ; frais de livraison par ville sans grille ; migration `20261215300000_parametres.sql`, 15 tests pgTAP |
| 8.2 | Fait (15/12/2026) : module Livraisons Android et Web (mes livraisons / toutes), livreur et date prévue, départ, livrée avec note, échec avec motif et nouvelle date, retour ; appel et WhatsApp du client ; date prévue dans le suivi client ; migration `20261215320000_livraisons.sql`, 21 tests pgTAP |
| 8.5 | Fait (15/12/2026) : tableau de bord Android et Web (à traiter, période, montants, à encaisser, commandes par jour, meilleures ventes, stock en alerte, définitions), accès selon les permissions ; migration `20261215380000_tableau_de_bord.sql`, 18 tests pgTAP |
| 8.6 | Fait (15/12/2026) : rapport « commandé / encaissé » par commande (RPC `admin_orders_report`, export CSV de l'admin Web), test de bout en bout `28_cloture_jalon8`, rapport de clôture `JALON_08_RAPPORT.md` ; migration `20261215400000_rapport_encaissements.sql` |
| 8.3 | Fait (15/12/2026) : encaissement à la réception (fiche commande Android et Web, bouton « Encaisser » dans les livraisons), reçus numérotés, reste à payer côté client, annulation avec motif, clôture automatique une fois payée, journal « Paiements » (période, total, répartition par moyen) ; migration `20261215340000_encaissements.sql`, 20 tests pgTAP |
| 8.4 | Fait (15/12/2026) : module Clients Android et Web (recherche, tris, indicateurs), fiche client (coordonnées, chiffres, adresses, commandes), suspension effective et réactivation, lien depuis la fiche commande ; migration `20261215360000_clients.sql`, 21 tests pgTAP |
