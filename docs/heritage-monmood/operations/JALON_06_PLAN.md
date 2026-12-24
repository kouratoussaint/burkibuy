# Jalon 6 — Tarification et commandes : plan

Référence : rapport de phase 1 §9 (J6), ADR-008 (tarification en PL/pgSQL), D4, D12.
Démonstration attendue : commande de bout en bout avec un prix serveur reproductible ; une soumission rejouée après
coupure ne crée aucun doublon.

| Lot | Contenu | Questions métier |
| --- | --- | --- |
| 6.1 | Règles tarifaires versionnées (grilles, brouillon, publication, une seule active), admin Web et Android | A6 (tarifs réels) |
| 6.2 | Devis serveur `compute_quote` : prix reproductible avec sa grille, devis figé et daté, prix affiché dans l'app | M1, M2, M4, M5 |
| 6.3 | Panier : création ou modèle « Commander » (D12), variante, quantité, répartition par tailles | M3 |
| 6.4 | Tunnel de commande, `place_order` idempotent, adresse, livraison ou retrait | A8, M8 |
| 6.5 | Suivi client, demandes de modification | M6 |
| 6.6 | Notifications in-app et push (Firebase, T5) | M10 (tout), M11 (+22667402044) |
| 6.7 | Module Commandes de l'administration (Android et Web) | — |

## Questions métier en attente : traitées comme des réglages, sans valeur supposée

| # | Question | Ce qui est livré en attendant |
| --- | --- | --- |
| A6 | Tarifs réels | Grille d'**essai** « tarifs fictifs » en brouillon (migration), signalée partout ; l'admin la remplace |
| M1 | Qui choisit la technique | Le client choisit parmi les techniques de la zone (la première par défaut) ; l'atelier confirme en revue (J7) |
| M2 | Surface facturée | Chaque règle de surface choisit sa mesure : zone entière ou boîte englobante de la création |
| M3 | Commande en série | Une ligne peut répartir la quantité entre plusieurs tailles ; quantité minimale en réglage (`orders.min_quantity` = 1) |
| M4 | Prix selon le contenu | Règles « supplément selon le contenu » (texte, image, forme), facultatives |
| M5 | Validité d'un devis | Réglage `pricing.quote_validity_hours` = 48 (provisoire) |
| A8 | Livraison | **Réponse du 15/12/2026** : livraison ou retrait au choix du client ; frais de livraison réglables par ville (règles « livraison » : ville précise, sinon frais par défaut, valables aussi pour « Autre localité ») ; modes activables (`orders.delivery_enabled`, `orders.pickup_enabled`) |
| M8 | Format du numéro de commande | Réglages `orders.number_prefix` = « MM- » et `orders.number_digits` = 6 (ex. MM-000125), à confirmer |
| — | Lieu de retrait | Réglage `orders.pickup_place` vide : « communiqué par l'atelier » tant qu'il n'est pas renseigné |
| M6 | Annulation par le client | Réglage `orders.client_cancel_statuses` = « reçue » seulement ; aucun frais (paiement à la réception) ; à confirmer |
| — | Demande de modification | Réglage `orders.change_request_statuses` = avant la fabrication (reçue, vérification, correction demandée) ; une demande en attente à la fois ; décision par l'équipe au jalon 7 |

## Avancement

| Lot | État |
| --- | --- |
| 6.1 | Fait (15/12/2026) : tables `pricing_rule_sets` / `pricing_rules` (champs par type de règle validés par la base, grille publiée figée), RPC `create_pricing_draft` et `publish_pricing_rule_set`, grille d'essai, écrans Tarification Web et Android ; 18 tests pgTAP |
| 6.2 | Fait (15/12/2026) : RPC `compute_quote` (grille active, techniques résolues, surface M2, suppléments M4, préparation par technique, palier de remise, minimum, quantité minimale M3), devis figés `price_quotes` (validité M5, non modifiables, recalcul identique avec leur grille), prix estimé dans l'aperçu Android ; 26 tests pgTAP |
| 6.3 | Fait (15/12/2026) : `cart_items` / `cart_item_lines` (écriture par RPC seulement), `add_to_cart` (dernière version enregistrée d'une création, ou modèle D12), `update_cart_item` (tailles M3, technique M1), `get_cart` (devis recalculé ligne par ligne, motif si non chiffrable) ; Android : « Ajouter au panier » dans l'aperçu, « Commander » d'un modèle, écran Panier (onglet Commandes), bouton de commande inactif jusqu'au lot 6.4 ; 20 tests pgTAP |
| 6.4 | Fait (15/12/2026) : `orders`, `order_items`, `order_item_lines`, `order_events` (lecture : client ou orders.read ; écriture par RPC), `place_order` (une transaction : devis recalculés et enregistrés, instantanés, statut « reçue » journalisé, panier vidé ; clé d'idempotence avec verrou ; total affiché vérifié), `delivery_quote`, numéro `MM-000001` ; création commandée non supprimable ; Android : tunnel Commander (mode, adresse, note, récapitulatif, confirmation), « Mes commandes » ; frais par ville choisis dans la liste des villes (Web et Android) ; 26 tests pgTAP |
| 6.5 | Fait (15/12/2026) : `get_order` (suivi complet, actions permises calculées par le serveur), `cancel_order` (M6 en réglage, rejouable), `change_requests` + `request_order_change` (message, et proposition de la dernière version de la création chiffrée avec l'écart de prix) + `withdraw_change_request` ; Android : écran de suivi (frise, demandes, articles, remise, montant, historique), annulation avec motif, demande de modification ; 26 tests pgTAP |
| 6.6 | Fait (15/12/2026) : notifications in-app (modèles modifiables, événements de commande, alertes d'équipe, Realtime), écran Notifications ADM-14 et cloche, administration des canaux et modèles (Android et Web), file d'envoi des canaux push / WhatsApp / SMS / e-mail (M10 « tout ») en attente de leurs fournisseurs, jetons d'appareil prêts, bouton « Contacter l'atelier » WhatsApp (M11) ; 27 tests pgTAP. Détail : `docs/architecture/NOTIFICATIONS.md` |
| 6.7 | Fait (15/12/2026) : `order_status_transitions` (21 transitions + annulation par l'équipe, permission et précondition par transition, étapes « système » réservées au serveur), `transition_order` (verrou optimiste, motif obligatoire quand requis), validation refusée sans revue humaine (module de revue au jalon 7), `decide_change_request` (refus motivé ; acceptation d'une nouvelle version : ligne et commande recalculées avec le devis proposé, retour en vérification), `order_notes` internes, `admin_list_orders` (recherche, filtre, compteurs), `admin_get_order` ; Android et Web : liste et fiche commande ; 34 tests pgTAP |
| 6.8 | Fait (15/12/2026) : rapport de clôture et scénario de démonstration (`JALON_06_RAPPORT.md`) |

## Calcul du devis (provisoire, à valider par l'atelier)

- Prix unitaire = prix de base (variante > article > général) + pour chaque zone imprimée : surface × FCFA/cm²
  (mesure choisie par la règle, M2) + forfait de zone + un supplément par type de contenu présent (M4).
- Préparation : une fois par technique utilisée sur la ligne.
- Remise : palier le plus élevé atteint par la quantité totale de la ligne, appliqué aux articles (pas à la préparation).
- Montant minimal : la ligne est portée au minimum si elle est en dessous.
- Arrondi au franc près, composant par composant ; livraison calculée au tunnel de commande (6.4).
- Technique d'une zone : celle choisie par le client si la zone l'accepte, sinon la première prévue (M1).
