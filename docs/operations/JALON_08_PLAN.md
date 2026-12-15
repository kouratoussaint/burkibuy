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

## Avancement

| Lot | État |
| --- | --- |
| Données de test | Fait (15/12/2026, demandé) : 20 T-shirts de démonstration sur staging et écran « Données de test » (voir rapport du jalon 7) |
| 8.1 | Fait (15/12/2026) : écran Paramètres Android et Web ; RPC `admin_get_settings` / `admin_update_settings` avec contrôles ; frais de livraison par ville sans grille ; migration `20261215300000_parametres.sql`, 15 tests pgTAP |
