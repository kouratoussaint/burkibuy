# Règles d'interface MON MOOD.

Ces règles complètent le Design System V1 (Thème B). Elles s'appliquent à l'application Android (client et admin) et à l'administration Web. Toute exception doit être justifiée dans la pull request.

## UI-01 — Tuiles blanches

Validée le 13 décembre 2026 (maquette « Compléter mon profil », planche 01 comme base).

**Règle.** Le fond de page est le blanc cassé `#F9FAFB`. Toute section de contenu (formulaire, liste, résumé, réglage) est posée sur une **tuile blanche** `#FFFFFF`. On ne pose jamais de contenu directement sur le fond de page, sauf le titre de l'écran, une courte phrase d'introduction et les éléments plein écran (splash, présentation).

| Propriété | Valeur | Token |
| --- | --- | --- |
| Fond de la tuile | `#FFFFFF` | `color.tile` |
| Coins | 16 px | `radius.tile` |
| Ombre | 0 1 px 3 px, noir 8 % | `shadow.light` |
| Marge intérieure | 16 px | `size.tilePadding` |
| Espace entre éléments | 14 px | `size.tileGap` |
| Espace entre tuiles | 16 px | `space.s4` |
| Marge latérale de page | 16 px | `size.pageGutter` |
| Titre de tuile | Poppins 15, demi-gras | — |
| Pastille d'icône du titre | 32 px, `#FFE7D1`, coins 8 px | `color.iconTint`, `size.tileIcon` |
| Champ à l'intérieur d'une tuile | fond `#F9FAFB`, bordure `#E5E7EB` | `color.fieldOnTile` |
| Élément mis en avant (ex. adresse par défaut) | bordure orange 1,5 px | `color.primary` |

**Champs.** Un champ posé sur une tuile a un fond gris clair ; un champ posé sur le fond de page (écrans d'authentification) reste blanc. En Flutter, `MmTile` applique ce fond automatiquement à tous ses champs. Sur le Web, la classe `.mm-tile` fait de même.

**Une tuile = un sujet.** Une tuile regroupe des informations d'un même thème (« Vos informations », « Adresse de livraison »). Au-delà d'environ 6 champs, on découpe en plusieurs tuiles.

**Listes.** Dans une liste d'objets (adresses, commandes, utilisateurs), chaque objet est sa propre tuile, séparée de la suivante par 8 à 12 px.

## UI-02 — Barre d'actions en bas d'écran

Sur un écran de saisie, les boutons d'action (Enregistrer, Plus tard) sont regroupés dans une **barre blanche fixée en bas**, avec une bordure supérieure `#E5E7EB` et une ombre légère vers le haut. Le bouton principal est toujours visible et accessible au pouce, même quand le formulaire défile. En Flutter : `MmActionBar`.

## UI-03 — Textes sur couleur (rappel D2)

Texte `#111827` sur l'orange `#FF7A00` et sur le vert `#10B981`. Le texte blanc n'est autorisé que sur le noir profond `#111827`.

## Composants

| Plateforme | Tuile | Barre d'actions |
| --- | --- | --- |
| Flutter | `MmTile(title:, icon:, trailing:, highlighted:, children:)` | `MmActionBar(children:)` |
| Web | `<section class="mm-tile">` + `<h2 class="mm-tile__title">` | `.mm-action-bar` |

L'élément de droite d'un titre de tuile (`trailing`) se réduit au besoin : aucun débordement sur un écran de 360 dp (Itel).

## UI-04 — Toasts en haut de l'écran (demandé le 13/12/2026)

- Les messages temporaires (toasts) s'affichent **en haut de l'écran**, sous la barre d'état, sur une tuile blanche avec une bande de couleur à gauche (succès #10B981, erreur #EF4444, attention #F59E0B, information #3B82F6) et l'icône correspondante.
- Un seul toast à la fois ; un nouveau remplace le précédent. Fermeture automatique (3 s par défaut), par appui ou en le glissant vers le haut. Annoncé par le lecteur d'écran.
- Composant unique : `MmToast.show(context, message, kind:)` (Flutter). Les `SnackBar` en bas d'écran ne sont plus utilisés. L'admin Web suivra la même règle quand il affichera des toasts.
- Les erreurs de formulaire restent affichées dans le bandeau de l'écran (`MmBanner`), comme sur la planche 11.

## Écrans conformes (13/12/2026)

| Écran | Plateforme | Tuiles | Barre d'actions |
| --- | --- | --- | --- |
| Compléter mon profil | Android | Vos informations, Adresse de livraison | Enregistrer, Plus tard |
| Mes adresses | Android | une tuile par adresse (par défaut en avant) | Ajouter une adresse |
| Nouvelle adresse / Modifier | Android | Nom, Localisation, Contact sur place, Par défaut | Enregistrer l'adresse |
| Onglet Profil | Android | en-tête du compte, menu | — |
| Administration (accueil, Utilisateurs & Rôles) | Android | un module / un compte par tuile, recherche sur tuile | — |
| Utilisateurs & Rôles | Web | barre de recherche sur tuile | — |

Les écrans d'authentification (fond blanc, champs blancs) ne sont pas concernés : ce sont des écrans plein écran au sens de UI-01.

## Vérification

- Test Flutter `Règle UI-01 : tuile blanche` (`apps/mobile/test/features/profile/profile_test.dart`) : fond `#FFFFFF`, champs `#F9FAFB`.
- Revue de pull request : tout nouvel écran utilise `MmTile` / `.mm-tile` ; une exception se justifie dans la PR.
