# Jalon 3 — Catalogue et stock : avancement

| Lot | Contenu | État |
| --- | --- | --- |
| 3.1 | Base du catalogue : catégories, produits, variantes, médias, favoris, RLS, bucket `catalog-public` | Fait (13/12/2026), appliqué sur staging, 24 tests pgTAP |
| 3.2 Web | Admin Web : Catalogue – Produits, Catégories, Variantes, fiche produit (variantes, photos) | Fait (13/12/2026), 8 tests |
| 3.2 Android | Module admin Android : catalogue (produits, catégories, fiche produit, variantes, photos) | Fait (13/12/2026), 8 tests |
| 3.3 | Côté client : Accueil, Boutique, recherche, filtres, fiche produit, favoris, hors connexion | Fait (14/12/2026), 11 tests |
| 3.4 | Stock (S1–S5) | À faire |

## Lot 3.2 Web — choix et limites

- Liste « Catalogue – Produits » fidèle à la maquette 09 : onglets Produits / Catégories / Variantes / Stocks, recherche, filtre, « + Ajouter un produit », vignette, catégorie, interrupteur Publié/Brouillon, actions.
- Colonnes « Prix de base » (Tarification, jalon 6) et « Stock » (lot 3.4) présentes mais sans valeur : aucune donnée inventée.
- Fiche produit : **pas de maquette dédiée** dans le dossier ; construite avec les composants validés (tuiles UI-01, barre d'actions UI-02).
- Photos réduites à 1600 px en WebP dans le navigateur avant envoi (réseaux mobiles) ; rangées sous `products/<id produit>/`.
- Règles portées par la base : un produit publié s'archive au lieu d'être supprimé ; une variante se retire (archivage) ; SKU et combinaison taille × couleur uniques.
- L'admin Web n'est pas encore hébergé (sous-domaine FasoSoft à décider, T7) : test possible en local (`pnpm dev`).

## Lot 3.2 Android — choix et limites

- Motifs des maquettes ADM-06 et ADM-08 : bouton « + » orange dans la barre, filtres en pastilles (Tous, Publiés, Brouillons, Archivés), tuiles avec vignette, catégorie, nombre de variantes, statut et chevron.
- Fiche produit (sans maquette dédiée) : tuiles Informations, Variantes (feuille du bas, SKU proposé, interrupteur de disponibilité, retrait), Photos et vues (appareil photo ou galerie, réduction à 1600 px JPEG, vignette = première photo, menu par photo) ; barre d'actions Enregistrer / Publier.
- Modèles 3D (.glb) : ajout depuis l'admin Web uniquement.
- Utilitaires Dart identiques à ceux de l'admin Web (adresse web, SKU, couleur), testés des deux côtés.

## Lot 3.3 — choix et limites

- Accueil, Boutique et Fiche produit d'après la planche 01 (Thème B) : bannière « Crée ton style. Affiche ton mood. », « Créer mon Mood », raccourcis catégories ; pastilles de catégories et grille 2 colonnes avec cœur ; photos à faire défiler, couleurs, tailles (indisponibles barrées), « Personnaliser ».
- **Écarts assumés, faute de données ou de fonctionnalité :** photo de la bannière à fournir (bannière orange sans photo) ; « Nos collections » (modèles prédéfinis, jalon 4) remplacé pour l'instant par « Nos produits » ; prix « À partir de … » affiché avec la Tarification (jalon 6) ; « Personnaliser » et « Créer » ouvrent l'éditeur au jalon 4 ; cloche = notifications du jalon 6.
- Hors connexion : le dernier catalogue chargé est conservé sur le téléphone (JSON) et les photos en cache disque ; recherche et filtres (catégorie et sous-catégories, taille, couleur, disponibles) fonctionnent sans réseau ; bandeau « Hors connexion : catalogue du … ».
- Favoris : table `favorites` (RLS), mise à jour immédiate à l'écran et annulée si le réseau échoue ; conservés par compte sur le téléphone ; accès Profil → Favoris.
- Correctif du Design System : tous les styles de texte du thème sont définis (titleSmall manquait : texte invisible sur certains écrans).
