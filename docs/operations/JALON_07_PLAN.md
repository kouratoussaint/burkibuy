# Jalon 7 — Boutique de créations : plan

**Réorientation du 15/12/2026 (D20).** La priorité devient une boutique : l'atelier publie ses créations, les clients
les commandent. L'aperçu 3D n'est plus prioritaire ; la création personnalisée vient après.
Ce jalon remplace, en priorité, le jalon 7 « Administration » du rapport de phase 1 (contrôle technique et revue
humaine), qui servait surtout aux créations des clients.

## Réponses du 15/12/2026

| Question | Réponse |
| --- | --- |
| Prix d'une création publiée | **Prix fixe saisi par l'atelier** |
| Un design sur plusieurs articles | **Oui** (même design sur T-shirt, sweat, mug…, chacun avec son prix) |
| Visuels de la fiche | **Photos réelles** déposées par l'atelier |
| Création personnalisée (éditeur) | **Masquée pour l'instant**, code conservé |

## Ce qui est réutilisé tel quel

Catalogue (articles, variantes, stock, photos, recherche, favoris), panier, tunnel de commande (livraison ou retrait,
frais par ville, `place_order` idempotent), suivi client, notifications, « Contacter » WhatsApp, admin Commandes
(liste, fiche, transitions pilotées par le serveur, notes), paiement à la réception.

## Ce qui est mis en pause (masqué, non supprimé)

Éditeur et onglet « Créer », bouton « Personnaliser », aperçu 3D, demandes de modification avec nouvelle version de
création, règles de prix à la surface (utiles plus tard pour la personnalisation). Interrupteur unique :
réglage `features.personalization` (faux par défaut).

## Modèle proposé

- **Création** (design de l'atelier) : nom, description, collection, fichier source pour la production (privé),
  statut brouillon / publiée / retirée.
- **Fiche boutique** = une création sur un article : prix fixe, variantes proposées (couleurs, tailles), supplément
  facultatif par taille, photos réelles (ordre, photo principale). Une création peut avoir plusieurs fiches.
- **Stock** : celui de l'article vierge par variante (S1), inchangé.
- **Prix** : `compute_quote` prend le prix fixe de la fiche (plus supplément de taille, remise par quantité et
  livraison si configurées) ; toujours calculé et figé par le serveur.
- **Commande d'une création de l'atelier** : pas de revue de création. Circuit : Reçue → **Confirmée par l'atelier**
  (réservation du stock, S2) → En production → Prête → Livrée / Retirée ; annulation selon M6.

## Lots

| Lot | Contenu |
| --- | --- |
| 7.1 | Base : créations, fiches boutique (prix fixe, variantes, supplément de taille), photos (stockage public), fichier source privé ; devis et panier acceptant une fiche ; interrupteur `features.personalization` ; tests |
| 7.2 | Admin Android et Web : publier une création (fichier, photos, articles et variantes, prix, collection), publier / retirer, aperçu de la fiche |
| 7.3 | Boutique client : accueil et boutique centrés sur les créations (photos, prix, collections, recherche, filtres), fiche création (photos, couleur, taille, quantité, Ajouter au panier / Commander) ; éditeur, « Créer » et 3D masqués |
| 7.4 | Commande simplifiée : confirmation par l'atelier (réservation du stock), statuts et notifications adaptés, admin Commandes ; fichier source joint à la commande pour l'atelier |
| 7.5 | Clôture : rapport, démonstration « je publie une création, un client la commande, l'atelier la confirme » |

## Après

J8 (inchangé) : production, livraison, encaissement. Plus tard : personnalisation (éditeur, revue humaine, 3D).

## Questions encore ouvertes

A6 (tarifs : désormais les prix fixes de tes fiches), M6 (annulation), M8 (numéro de commande), lieu de retrait,
fournisseurs de notifications, nouveau logo (fichier non reçu).
