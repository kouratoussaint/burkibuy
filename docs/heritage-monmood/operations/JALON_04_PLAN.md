# Jalon 4 — Personnalisation 2D : plan

Référence : Lot 07 (§3, §4, §5, §11, §12), ADR-003, ADR-009, ADR-012. Durée prévue : 6 à 8 semaines.

| Lot | Contenu | Dépend de |
| --- | --- | --- |
| 4.1 | Format du document de création (JSON Schema, source de vérité) et moteur de design `mm_design_engine` (Dart pur) : éléments, boîtes normalisées, conversion mm, calques, annuler/rétablir, contrôle des limites de zone, métriques, migrations | — |
| 4.2 | Zones de personnalisation : base (dimensions mm, marges, techniques, éléments autorisés, versions) et administration Web/Android | Saisie des dimensions réelles par l'atelier (**A9**) pour la démonstration |
| 4.3 | Éditeur 2D Android : texte, images, formes, manipulation, calques, guides et avertissements | Polices (**M13**) |
| 4.4 | Imports d'images validés (formats, taille, original conservé) | **M14** |
| 4.5 | Créations : enregistrement, sauvegarde automatique, reprise après fermeture forcée, versions immuables, synchronisation | — |
| 4.6 | Modèles prédéfinis versionnés (éléments modifiables / verrouillés), « Nos collections » | — |
| 4.7 | Rendu TypeScript canonique et tests de parité avec le rendu Flutter ; aperçu 2D de repli | — |

Les informations A9, M13 et M14 ne sont pas inventées : le moteur accepte toutes les valeurs ; les listes réelles seront des paramètres saisis par l'équipe.

## Avancement

| Lot | État |
| --- | --- |
| 4.1 | Fait (14/12/2026) : JSON Schema v1 + 4 exemples (validés par Ajv et par Dart), moteur `mm_design_engine` (22 tests), ADR-003 accepté |
| 4.2 | Fait (14/12/2026) : techniques (sublimation, DTF, sérigraphie, flex), zones par produit ou variante (dimensions mm, marge, face, éléments autorisés, techniques, version incrémentée à chaque changement de dimensions), admin Web (Personnalisation → Zones) et Android (maquette ADM-06) ; 18 tests pgTAP, 4 Web, 4 Android |
| 4.3 | Fait (14/12/2026) : atelier « Mon design » (maquette planche 06/12 n° 9) ouvert par « Personnaliser » sur la variante choisie ; zones actives de la variante ; texte (13 polices M13, graisses disponibles, taille, alignement, couleur, interligne), formes (rectangle, ellipse, triangle ; remplissage, contour), déplacer au doigt, agrandir et tourner à deux doigts ou par poignées, aimantation sur le centre et la marge de sécurité, calques (ordre, masquer, verrouiller), dupliquer, centrer, supprimer, annuler/rétablir ; avertissements hors zone / près du bord. Pas encore : images (4.4), enregistrement (4.5), aperçu 3D |
| 4.4 | Fait (14/12/2026) : outil « Image » de l'atelier selon M14 — case des droits obligatoire, galerie ou appareil photo, contrôle du format réel (JPEG, PNG, WebP ; HEIC converti en JPEG ; SVG, PDF, GIF refusés), 15 Mo, 300 px minimum, réduction au-delà de 8 000 px, original envoyé sans recompression, copie allégée de 1 600 px pour l'éditeur, 10 images par création, recadrage (Carré, Toute l'image, libre). Serveur : bucket privé `user-uploads`, table `assets` (non modifiable), `register_upload` qui revérifie les règles et la taille réelle, 60 imports par heure au plus ; 20 tests pgTAP, 11 Android |
| 4.5 | Fait (14/12/2026) : sauvegarde automatique sur le téléphone 1,5 s après chaque modification, et tout de suite quand l'application passe en arrière-plan (reprise après fermeture forcée). Envoi au serveur avec numéro de révision ; en conflit (autre appareil), les deux versions sont gardées et le client choisit (la sienne, l'autre, les deux). « Enregistrer » = version immuable numérotée. Onglet Créer (planche 12 n° 8) et « Mes créations » (Voir tout, Profil) : ouvrir, renommer, dupliquer, supprimer, état (enregistrée, sur ce téléphone, modifiée ailleurs). Serveur : `creations`, `creation_versions` (inaltérables), `save_creation` (contrôle produit, zones, images du client, 10 images, 1 Mo) ; 22 tests pgTAP, 12 Android |
| 4.6 | Fait (14/12/2026) : collections (« Nos collections » sur l'Accueil, page des collections, « Utiliser un modèle »), modèles liés à un produit, conçus par l'équipe dans l'atelier Android (brouillon enregistré sur le serveur, « Figer pour le client » / « Rendre modifiable »), versions publiées immuables (templates.publish), archivage. D12 sur la fiche produit : « Commander » + « Personnaliser », ou « Commander » seul ; la commande elle-même arrive au jalon 6. Une création d'après un modèle garde sa version ; le serveur refuse toute modification d'un élément figé. Admin web : collections, modèles, réglage D12, publication (le dessin se fait sur Android). Pas encore : images dans les modèles (bucket `template-assets`). 24 tests pgTAP, 9 Android, 3 web |
| 4.7 | Fait (14/12/2026) : `packages/design_renderer_ts` (document → SVG en mm, textes en tracés depuis les mêmes polices, `packages/creation_schema/fonts.json` source unique vérifiée côté Flutter) ; 6 créations de référence (13 polices, multiligne, rotation, réduction, formes, image recadrée transparente) rendues par Flutter (`apps/mobile/test/parity`) et comparées au rendu TypeScript (écart ≤ 1 % de pixels, encre à 1 mm près) ; CI `ci-render`. Aperçu 2D de repli derrière « Aperçu 3D » (couleur de la variante, zone par zone). Rapport : `JALON_04_RAPPORT.md` |
