# Modèles 3D de l'aperçu (jalon 5)

Moteur : model_viewer_plus (ADR-004, D13). Un modèle 3D est un fichier **GLB** (glTF binaire).

## Modèles provisoires (lot 5.4)

Cinq formes génériques, générées par `scripts/models3d/generate_models.py`, embarquées dans l'application
Android (`apps/mobile/assets/models_3d/`, ≈ 0,7 Mo au total) et décrites dans
`packages/creation_schema/models_3d.json` :

| Modèle | Dimensions utilisées (courantes, pas celles de l'atelier) | Faces imprimables |
| --- | --- | --- |
| Tee-shirt | silhouette 720 × 720 mm | avant, dos, manches (vues de face) |
| Mug | Ø 82 × 95 mm (11 oz), anse au dos | tour complet ; avant = face opposée à l'anse |
| Gourde | Ø 72 × 190 mm de corps, bouchon | tour complet |
| Tote bag | 380 × 420 mm, deux anses | avant, dos |
| Coque de téléphone | 75 × 155 mm | dos de la coque |

L'admin choisit le modèle de chaque produit (Personnalisation → Zones, tuile « Aperçu 3D », permission
zones.manage). Sans modèle, l'aperçu reste en 2D. Ils sont signalés « provisoires » au client et à l'admin.

## Comment la création est posée sur le modèle

- Le matériau nommé **`impression`** reçoit une texture dessinée par l'application : couleur de la variante
  partout, puis chaque zone de la création dans la face du modèle qui correspond à la face de la zone
  (avant, dos, côté gauche, côté droit, autre). Une face absente du modèle utilise la face principale.
- Chaque face connaît sa taille réelle en millimètres : la zone y est posée **à sa taille réelle**.
- Position : la position d'aperçu de la zone (`preview_box`) si elle est renseignée, sinon un centre
  par défaut propre au modèle (poitrine pour le tee-shirt, face opposée à l'anse pour le mug…).
- Faces « tour complet » (mug, gourde) : une zone qui dépasse un bord continue de l'autre côté.

## Préparer un vrai modèle (atelier ou graphiste 3D, question A10)

Pour qu'un modèle réel remplace un modèle provisoire (dépôt : lot 5.5, ci-dessous) :

1. Format GLB, unités en mètres, axe Y vers le haut, **face avant de l'article tournée vers +Z**.
2. Les surfaces imprimables utilisent un matériau nommé exactement `impression`, avec une texture de base
   (n'importe laquelle : elle est remplacée). Les autres parties (intérieur, bouchon…) ont leurs propres matériaux.
3. Dépliage UV : chaque face imprimable occupe un rectangle de la texture, **sans déformation** (pixels carrés),
   face avant à l'endroit ; le dos est déplié comme vu de derrière.
4. Décrire les faces **dans le fichier** (recommandé) : propriété `extras.monmood` de `asset` du glTF, même forme
   qu'un modèle de `models_3d.json` :

   ```json
   "asset": { "version": "2.0", "extras": { "monmood": {
     "default_face": "front",
     "texture": [2048, 1024],
     "faces": {
       "front": { "uv": [0, 0, 0.5, 1], "mm": [520, 700], "center": [0.5, 0.35] },
       "back":  { "uv": [0.5, 0, 1, 1], "mm": [520, 700], "center": [0.5, 0.30] }
     } } } }
   ```

   `uv` = rectangle de la face dans la texture (0..1, origine en haut à gauche), `mm` = sa taille réelle,
   `center` = position habituelle d'impression dans la face (0..1), `wrap: true` pour une face qui fait le tour.
   Sans cette description, les faces sont disposées comme celles du modèle provisoire du même type : le dépliage UV
   doit alors reprendre exactement les mêmes rectangles.
5. Poids conseillé : moins de 175 000 triangles et moins de 2 Mo, pour les téléphones modestes (au-delà : avertissement, pas de refus).
6. Coordonnées de texture **entre 0 et 1** : des UV en millimètres de patron (export Marvelous Designer, CLO…) doivent être remises à l'échelle, sinon la création se répète en mosaïque.

## Déposer le modèle de l'atelier (lot 5.5)

Admin Web **ou Android** → Personnalisation → Zones → produit → tuile « Aperçu 3D » → « Déposer le modèle de
l'atelier » (permission zones.manage). Le fichier est contrôlé **avant l'envoi**, avec les mêmes règles des deux
côtés (`glb.ts` et `glb_inspection.dart`, testées aussi sur les 5 modèles provisoires) :

| Contrôle | Refus | Avertissement |
| --- | --- | --- |
| Format | pas un GLB glTF 2.0, fichier endommagé | — |
| Taille | plus de 10 Mo | plus de 2 Mo |
| Matériau(x) `impression` | absent, surface sans coordonnées UV, ou UV hors de 0..1 | — |
| Détail | — (jamais un refus, choix du 15/12/2026) | plus de 175 000 triangles |
| Faces décrites par le fichier | description invalide (mêmes règles que la base) | — |

On choisit ensuite le **type d'article** (tee-shirt, mug…) : il sert de disposition des faces si le fichier n'en décrit
pas. Le fichier va dans le bucket public `models-3d`, dossier du produit (`<produit>/<uuid>.glb`). La base vérifie
que le fichier existe, qu'il est rangé dans le dossier de son produit, et la description des faces.
Choisir ensuite un modèle provisoire ou « Aucun » supprime le fichier. Sur Android, le fichier est choisi dans les
fichiers du téléphone (Téléchargements, Drive…).
Côté client, l'aperçu télécharge le fichier (mis en cache par la WebView) ; il n'est plus signalé « provisoire ».

## Exemple : tee-shirt Sketchfab (15/12/2026)

« T Shirt » de funlab117 (Sketchfab, licence **CC BY 4.0** : crédit obligatoire dans l'application) : 237 938 triangles,
UV en millimètres de patron, matériaux non nommés « impression ». Rendu conforme sans toucher à la géométrie : UV des
patrons remises à l'échelle (devant 51 × 70 cm, dos 51 × 73 cm, manches 40 × 20 cm), matériaux renommés, rotation de 29°
pour tourner le devant vers +Z, faces décrites dans le fichier. Fichier : `T-shirt-MONMOOD.glb` (6,5 Mo), remis au
porteur de projet ; il ne figure pas dans le dépôt.
