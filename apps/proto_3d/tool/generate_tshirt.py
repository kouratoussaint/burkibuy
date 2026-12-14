"""Modèle de mesure : tee-shirt généré (J5, protocole 6.6).

Silhouette 2D « gonflée » en volume (face avant et dos), ~20 000 triangles, UV :
face avant sur la moitié gauche de la texture, dos sur la moitié droite.
Ce n'est pas le visuel final : il sert à mesurer les moteurs 3D dans les mêmes conditions,
en attendant le modèle de l'atelier (question A10).

    python3 tool/generate_tshirt.py   # écrit assets/tshirt.glb
"""
import io
import numpy as np
import triangle
import trimesh
from PIL import Image
from shapely.geometry import Polygon, Point

# Silhouette en mètres (largeur ~0,56 m, hauteur ~0,72 m), origine au centre.
OUTLINE = [
    (-0.09, 0.36), (-0.05, 0.33), (0.0, 0.32), (0.05, 0.33), (0.09, 0.36),   # encolure
    (0.20, 0.33), (0.36, 0.20), (0.30, 0.10), (0.21, 0.16),                  # épaule, manche droite
    (0.21, -0.36), (-0.21, -0.36),                                             # bas
    (-0.21, 0.16), (-0.30, 0.10), (-0.36, 0.20), (-0.20, 0.33),               # manche gauche
]
DEPTH = 0.06          # demi-épaisseur maximale (m)
MAX_AREA = 0.00006    # aire max d'un triangle de la grille 2D (m²)

poly = Polygon(OUTLINE)
n = len(OUTLINE)
tri = triangle.triangulate(
    {'vertices': np.array(OUTLINE), 'segments': np.array([[i, (i + 1) % n] for i in range(n)])},
    f'pq30a{MAX_AREA:.8f}',
)
v2 = tri['vertices']
faces2 = tri['triangles']
boundary = poly.exterior
dist = np.array([boundary.distance(Point(p)) for p in v2])
dn = np.clip(dist / dist.max(), 0, 1)
z = DEPTH * np.sqrt(1 - (1 - dn) ** 2)   # profil arrondi, nul sur le bord

minx, miny, maxx, maxy = poly.bounds
uv_x = (v2[:, 0] - minx) / (maxx - minx)
uv_y = (v2[:, 1] - miny) / (maxy - miny)

# Avant (z > 0) et dos (z < 0) ; les sommets du bord sont dupliqués (UV différentes) :
# une couture, comme un vrai vêtement.
front = np.column_stack([v2[:, 0], v2[:, 1], z])
back = np.column_stack([v2[:, 0], v2[:, 1], -z])
vertices = np.vstack([front, back])
uv = np.vstack([
    np.column_stack([uv_x * 0.5, uv_y]),                  # avant : moitié gauche
    np.column_stack([0.5 + (1 - uv_x) * 0.5, uv_y]),      # dos : moitié droite, vu de dos
])
m = len(v2)
faces = np.vstack([faces2, faces2[:, ::-1] + m])

texture = Image.new('RGB', (1024, 512), (245, 245, 245))
material = trimesh.visual.material.PBRMaterial(
    name='tissu',
    baseColorTexture=texture,
    baseColorFactor=[255, 255, 255, 255],
    metallicFactor=0.0,
    roughnessFactor=0.9,
    doubleSided=False,
)
mesh = trimesh.Trimesh(
    vertices=vertices,
    faces=faces,
    visual=trimesh.visual.TextureVisuals(uv=uv, material=material),
    process=False,
)
mesh.fix_normals()
glb = trimesh.Scene(mesh).export(file_type='glb')
open('assets/tshirt.glb', 'wb').write(glb)
print(f'{len(faces)} triangles, {len(vertices)} sommets, {len(glb) / 1024:.0f} Ko')
