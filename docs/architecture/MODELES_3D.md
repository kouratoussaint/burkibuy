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

Pour qu'un modèle réel remplace un modèle provisoire (dépôt prévu au lot 5.5) :

1. Format GLB, unités en mètres, axe Y vers le haut, **face avant de l'article tournée vers +Z**.
2. Les surfaces imprimables utilisent un matériau nommé exactement `impression`, avec une texture de base
   (n'importe laquelle : elle est remplacée). Les autres parties (intérieur, bouchon…) ont leurs propres matériaux.
3. Dépliage UV : chaque face imprimable occupe un rectangle de la texture, **sans déformation** (pixels carrés),
   face avant à l'endroit ; le dos est déplié comme vu de derrière.
4. Fournir pour chaque face : son rectangle dans la texture, sa taille réelle en mm et la position habituelle
   d'impression (comme dans `models_3d.json`).
5. Poids conseillé : moins de 30 000 triangles et moins de 2 Mo, pour les téléphones modestes.
