"""Modèles 3D PROVISOIRES des articles MON MOOD. (jalon 5, lot 5.4).

Formes simples générées par programme, aux dimensions courantes du marché (pas celles de
l'atelier, question A9) : tee-shirt, mug, gourde, tote bag, coque de téléphone. Elles servent à
faire fonctionner l'aperçu 3D en attendant les vrais modèles (question A10) ; l'admin choisit un
modèle par produit et pourra le remplacer par un fichier GLB réel (lot 5.5).

Chaque modèle a un matériau « impression » dont la texture reçoit la création : la texture entière
est d'abord remplie de la couleur de la variante, puis chaque zone est dessinée dans la « face »
du modèle qui correspond à la face de la zone (front, back, left, right, other). Les faces sont
décrites dans models_3d.json :

  uv     rectangle de la face dans la texture [u0, v0, u1, v1], origine en haut à gauche ;
  mm     taille physique de ce rectangle (pour placer la zone à l'échelle) ;
  center position par défaut du centre de la zone dans la face (0..1), si la zone n'a pas de
         position d'aperçu (preview_box) ;
  wrap   la face fait le tour de l'objet (mug, gourde) : une zone qui dépasse le bord est
         dessinée aussi de l'autre côté.

Repère : Y vers le haut, la face avant regarde +Z (caméra de model-viewer), unités en mètres.

    pip install trimesh triangle shapely pillow
    python3 scripts/models3d/generate_models.py
"""
import json
import math
from pathlib import Path

import numpy as np
import triangle
import trimesh
from PIL import Image
from shapely.geometry import Point, Polygon, box

ROOT = Path(__file__).resolve().parents[2]
OUT_GLB = ROOT / 'apps/mobile/assets/models_3d'
OUT_META = [ROOT / 'packages/creation_schema/models_3d.json', OUT_GLB / 'models_3d.json']

WHITE = Image.new('RGB', (8, 8), (255, 255, 255))


def material(name, rgb=None, roughness=0.8, textured=False):
    return trimesh.visual.material.PBRMaterial(
        name=name,
        baseColorTexture=WHITE if textured else None,
        baseColorFactor=[*(rgb or (255, 255, 255)), 255],
        metallicFactor=0.0,
        roughnessFactor=roughness,
        doubleSided=False,
    )


def mesh(vertices, faces, uv_img, mat):
    """uv_img : coordonnées d'image (v vers le bas) ; trimesh les retourne à l'export glTF."""
    uv = np.column_stack([uv_img[:, 0], 1.0 - uv_img[:, 1]])
    m = trimesh.Trimesh(
        vertices=np.asarray(vertices, float),
        faces=np.asarray(faces, int),
        visual=trimesh.visual.TextureVisuals(uv=uv, material=mat),
        process=False,
    )
    return m


CORNER = (0.999, 0.999)  # pixel de coin : couleur de la variante, pour les parties non imprimées


def corner_uv(n):
    return np.tile(np.array(CORNER), (n, 1))


def grid_faces(rows, cols, flip=False):
    """Faces d'une grille (rows+1) × (cols+1) de sommets rangés ligne par ligne."""
    f = []
    for r in range(rows):
        for c in range(cols):
            a = r * (cols + 1) + c
            b, d = a + 1, a + cols + 1
            e = d + 1
            f += [[a, d, b], [b, d, e]] if not flip else [[a, b, d], [b, e, d]]
    return np.array(f)


def surface_of_revolution(profile, segments, u_offset=0.5):
    """profile : liste (rayon, y) de haut en bas. Retourne sommets, faces, u, ligne (v)."""
    rows = len(profile) - 1
    verts, us, rws = [], [], []
    for i, (r, y) in enumerate(profile):
        for s in range(segments + 1):
            u = s / segments
            phi = 2 * math.pi * (u - u_offset)  # u = 0,5 face à +Z
            verts.append((r * math.sin(phi), y, r * math.cos(phi)))
            us.append(u)
            rws.append(i)
    return np.array(verts), grid_faces(rows, segments), np.array(us), np.array(rws)


def disc(radius, y, segments, up):
    verts = [(0, y, 0)] + [
        (radius * math.sin(2 * math.pi * s / segments), y, radius * math.cos(2 * math.pi * s / segments))
        for s in range(segments)
    ]
    faces = [[0, 1 + s, 1 + (s + 1) % segments] for s in range(segments)]
    if not up:
        faces = [f[::-1] for f in faces]
    return np.array(verts), np.array(faces)


def tube(path, normal_hint, radius, sides=16):
    """Tube le long d'une courbe (poignée, anses)."""
    path = np.asarray(path, float)
    verts = []
    for i, p in enumerate(path):
        t = path[min(i + 1, len(path) - 1)] - path[max(i - 1, 0)]
        t /= np.linalg.norm(t)
        b = np.asarray(normal_hint, float)
        b = b - t * np.dot(b, t)
        b /= np.linalg.norm(b)
        n = np.cross(t, b)
        for s in range(sides + 1):
            a = 2 * math.pi * s / sides
            verts.append(p + radius * (math.cos(a) * n + math.sin(a) * b))
    return np.array(verts), grid_faces(len(path) - 1, sides, flip=True)


def scene_export(meshes, name):
    scene = trimesh.Scene()
    for i, m in enumerate(meshes):
        scene.add_geometry(m, node_name=f'{name}_{i}', geom_name=f'{name}_{i}')
    data = scene.export(file_type='glb')
    (OUT_GLB / f'{name}.glb').write_bytes(data)
    tris = sum(len(m.faces) for m in meshes)
    print(f'{name}.glb : {tris} triangles, {len(data) / 1024:.0f} Ko')
    return tris, len(data)


def texture_size(width, mm_w, mm_h):
    """Hauteur proportionnelle (pixels carrés : la création n'est pas déformée)."""
    return [width, max(64, round(width * mm_h / mm_w))]


# --- Tee-shirt (même silhouette que le banc de mesure du lot 5.1) --------------------------

def tshirt():
    outline = [
        (-0.09, 0.36), (-0.05, 0.33), (0.0, 0.32), (0.05, 0.33), (0.09, 0.36),
        (0.20, 0.33), (0.36, 0.20), (0.30, 0.10), (0.21, 0.16),
        (0.21, -0.36), (-0.21, -0.36),
        (-0.21, 0.16), (-0.30, 0.10), (-0.36, 0.20), (-0.20, 0.33),
    ]
    poly = Polygon(outline)
    n = len(outline)
    tri = triangle.triangulate(
        {'vertices': np.array(outline), 'segments': np.array([[i, (i + 1) % n] for i in range(n)])}, 'pq30a0.00006000'
    )
    v2, f2 = tri['vertices'], tri['triangles']
    dist = np.array([poly.exterior.distance(Point(p)) for p in v2])
    z = 0.06 * np.sqrt(1 - (1 - np.clip(dist / dist.max(), 0, 1)) ** 2)
    minx, miny, maxx, maxy = poly.bounds
    xn = (v2[:, 0] - minx) / (maxx - minx)
    yn = (maxy - v2[:, 1]) / (maxy - miny)
    front = mesh(np.column_stack([v2, z]), f2, np.column_stack([xn * 0.5, yn]), material('impression', textured=True))
    back = mesh(
        np.column_stack([v2, -z]), f2[:, ::-1], np.column_stack([0.5 + (1 - xn) * 0.5, yn]),
        material('impression', textured=True),
    )
    tris, size = scene_export([trimesh.util.concatenate([front, back])], 'tshirt')
    mm = [round((maxx - minx) * 1000), round((maxy - miny) * 1000)]
    return {
        'key': 'tshirt',
        'name': 'Tee-shirt',
        'texture': [2048, 1024],
        'default_face': 'front',
        'faces': {
            'front': {'uv': [0, 0, 0.5, 1], 'mm': mm, 'center': [0.5, 0.38]},
            'back': {'uv': [0.5, 0, 1, 1], 'mm': mm, 'center': [0.5, 0.34]},
            # Manches vues de face : gauche du porteur = droite de l'image.
            'left': {'uv': [0, 0, 0.5, 1], 'mm': mm, 'center': [0.9, 0.27]},
            'right': {'uv': [0, 0, 0.5, 1], 'mm': mm, 'center': [0.1, 0.27]},
        },
    }, tris, size


# --- Mug 11 oz (≈ 82 × 95 mm) --------------------------------------------------------------

def mug():
    r, h, wall, seg = 0.041, 0.095, 0.003, 96
    top, bottom = h / 2, -h / 2
    rows = 12
    profile = [(r, top - (top - bottom) * i / rows) for i in range(rows + 1)]
    v, f, u, row = surface_of_revolution(profile, seg)
    outer = mesh(v, f, np.column_stack([u, row / rows]), material('impression', textured=True))
    # Intérieur, bord et fonds : blanc (pas imprimé).
    inner_profile = [(r - wall, bottom + 0.006), (r - wall, top)]
    vi, fi, _, _ = surface_of_revolution(inner_profile, seg)
    rim_profile = [(r - wall, top), (r, top)]
    vr, fr, _, _ = surface_of_revolution(rim_profile, seg)
    vb, fb = disc(r - wall, bottom + 0.006, seg, up=True)
    white = material('interieur', (250, 250, 250), roughness=0.3)
    inside = trimesh.util.concatenate([
        mesh(vi, fi, corner_uv(len(vi)), white),
        mesh(vr, fr, corner_uv(len(vr)), white),
        mesh(vb, fb, corner_uv(len(vb)), white),
    ])
    vd, fd = disc(r, bottom, seg, up=False)
    # Anse au dos (-Z), dans le plan YZ.
    path = [(0, 0.030 * math.sin(t), -(r - 0.002) - 0.024 * math.cos(t)) for t in np.linspace(-math.pi / 2, math.pi / 2, 40)]
    vh, fh = tube(path, (1, 0, 0), 0.0055)
    body = trimesh.util.concatenate([
        outer,
        mesh(vd, fd, corner_uv(len(vd)), material('impression', textured=True)),
        mesh(vh, fh, corner_uv(len(vh)), material('impression', textured=True)),
    ])
    tris, size = scene_export([body, inside], 'mug')
    mm = [round(2 * math.pi * r * 1000), round(h * 1000)]
    wrap = {'uv': [0, 0, 1, 1], 'mm': mm, 'wrap': True}
    return {
        'key': 'mug',
        'name': 'Mug',
        'texture': texture_size(1024, *mm),
        'default_face': 'front',
        'faces': {
            'front': {**wrap, 'center': [0.5, 0.5]},
            'back': {**wrap, 'center': [0.0, 0.5]},
            'left': {**wrap, 'center': [0.25, 0.5]},
            'right': {**wrap, 'center': [0.75, 0.5]},
            'other': {**wrap, 'center': [0.5, 0.5]},
        },
    }, tris, size


# --- Gourde (≈ 72 × 260 mm) ----------------------------------------------------------------

def gourde():
    r, body_h, seg = 0.036, 0.19, 96
    bottom = -0.13
    top = bottom + body_h
    rows = 16
    profile = [(r, top - body_h * i / rows) for i in range(rows + 1)]
    v, f, u, row = surface_of_revolution(profile, seg)
    body = mesh(v, f, np.column_stack([u, row / rows]), material('impression', textured=True))
    # Épaule et goulot : même matériau, couleur de la variante (coin de texture).
    shoulder = [(r, top), (r * 0.92, top + 0.012), (r * 0.7, top + 0.024), (0.017, top + 0.032), (0.017, top + 0.04)]
    vs, fs, _, _ = surface_of_revolution(shoulder, seg)
    vd, fd = disc(r, bottom, seg, up=False)
    cap_profile = [(0.0195, top + 0.07), (0.0195, top + 0.038)]
    vc, fc, _, _ = surface_of_revolution(cap_profile, seg)
    vt, ft = disc(0.0195, top + 0.07, seg, up=True)
    cap_mat = material('bouchon', (75, 85, 99), roughness=0.5)
    printed = trimesh.util.concatenate([
        body,
        mesh(vs, fs, corner_uv(len(vs)), material('impression', textured=True)),
        mesh(vd, fd, corner_uv(len(vd)), material('impression', textured=True)),
    ])
    cap = trimesh.util.concatenate([mesh(vc, fc, corner_uv(len(vc)), cap_mat), mesh(vt, ft, corner_uv(len(vt)), cap_mat)])
    tris, size = scene_export([printed, cap], 'gourde')
    mm = [round(2 * math.pi * r * 1000), round(body_h * 1000)]
    wrap = {'uv': [0, 0, 1, 1], 'mm': mm, 'wrap': True}
    return {
        'key': 'gourde',
        'name': 'Gourde',
        'texture': texture_size(1024, *mm),
        'default_face': 'front',
        'faces': {
            'front': {**wrap, 'center': [0.5, 0.5]},
            'back': {**wrap, 'center': [0.0, 0.5]},
            'left': {**wrap, 'center': [0.25, 0.5]},
            'right': {**wrap, 'center': [0.75, 0.5]},
            'other': {**wrap, 'center': [0.5, 0.5]},
        },
    }, tris, size


# --- Tote bag (≈ 380 × 420 mm) -------------------------------------------------------------

def panel(w, h, z, facing_front, u_range, rows=8, cols=8):
    xs = np.linspace(-w / 2, w / 2, cols + 1)
    ys = np.linspace(h / 2, -h / 2, rows + 1)
    verts, uvs = [], []
    for j, y in enumerate(ys):
        for i, x in enumerate(xs):
            verts.append((x, y, z))
            xn = i / cols if facing_front else 1 - i / cols  # dos : lu de derrière
            uvs.append((u_range[0] + xn * (u_range[1] - u_range[0]), j / rows))
    faces = grid_faces(rows, cols)
    if not facing_front:
        faces = faces[:, ::-1]
    return np.array(verts), faces, np.array(uvs)


def tote():
    w, h, t = 0.38, 0.42, 0.012
    mat = material('impression', textured=True)
    vf, ff, uf = panel(w, h, t / 2, True, (0, 0.5))
    vb, fb, ub = panel(w, h, -t / 2, False, (0.5, 1))
    parts = [mesh(vf, ff, uf, mat), mesh(vb, fb, ub, mat)]
    # Tranches (côtés et fond) : couleur de la variante, légèrement en retrait des faces
    # imprimées pour ne pas se superposer à elles.
    edges = trimesh.creation.box(extents=(w * 0.998, h * 0.998, t * 0.9))
    edges = mesh(edges.vertices, edges.faces, corner_uv(len(edges.vertices)), mat)
    # Anses : arcs au-dessus du sac, devant et derrière.
    for z in (t / 2 + 0.003, -t / 2 - 0.003):
        path = [(0.085 * math.cos(a), h / 2 + 0.2 * math.sin(a), z) for a in np.linspace(0.02, math.pi - 0.02, 40)]
        vh, fh = tube(path, (0, 0, 1), 0.006)
        parts.append(mesh(vh, fh, corner_uv(len(vh)), mat))
    tris, size = scene_export([trimesh.util.concatenate([*parts, edges])], 'tote-bag')
    mm = [round(w * 1000), round(h * 1000)]
    return {
        'key': 'tote-bag',
        'name': 'Tote bag',
        'texture': [2048, max(64, round(1024 * h / w))],
        'default_face': 'front',
        'faces': {
            'front': {'uv': [0, 0, 0.5, 1], 'mm': mm, 'center': [0.5, 0.5]},
            'back': {'uv': [0.5, 0, 1, 1], 'mm': mm, 'center': [0.5, 0.5]},
        },
    }, tris, size


# --- Coque de téléphone générique (≈ 75 × 155 mm) --------------------------------------------

def coque():
    w, h, t, rc = 0.075, 0.155, 0.010, 0.010
    shape = box(-w / 2 + rc, -h / 2 + rc, w / 2 - rc, h / 2 - rc).buffer(rc, quad_segs=8)
    ring = np.array(shape.exterior.coords)[:-1]
    n = len(ring)
    tri = triangle.triangulate(
        {'vertices': ring, 'segments': np.array([[i, (i + 1) % n] for i in range(n)])}, 'pq30a0.00002000'
    )
    v2, f2 = tri['vertices'], tri['triangles']
    xn = (v2[:, 0] + w / 2) / w
    yn = (h / 2 - v2[:, 1]) / h
    mat = material('impression', textured=True)
    # Le dos imprimé de la coque regarde la caméra (+Z).
    printed = mesh(np.column_stack([v2, np.full(len(v2), t / 2)]), f2, np.column_stack([xn, yn]), mat)
    phone_side = mesh(
        np.column_stack([v2, np.full(len(v2), -t / 2)]), f2[:, ::-1], corner_uv(len(v2)),
        material('ecran', (17, 24, 39), roughness=0.2),
    )
    sv, sf = [], []
    for i in range(n):
        a, b = ring[i], ring[(i + 1) % n]
        k = len(sv)
        sv += [(*a, t / 2), (*b, t / 2), (*a, -t / 2), (*b, -t / 2)]
        sf += [[k, k + 2, k + 1], [k + 1, k + 2, k + 3]]
    sides = mesh(np.array(sv), np.array(sf), corner_uv(len(sv)), mat)
    tris, size = scene_export([trimesh.util.concatenate([printed, sides]), phone_side], 'coque')
    mm = [round(w * 1000), round(h * 1000)]
    return {
        'key': 'coque',
        'name': 'Coque de téléphone',
        'texture': [512, round(512 * h / w)],
        'default_face': 'back',
        'faces': {'back': {'uv': [0, 0, 1, 1], 'mm': mm, 'center': [0.5, 0.5]}},
    }, tris, size


def main():
    OUT_GLB.mkdir(parents=True, exist_ok=True)
    models = []
    for build in (tshirt, mug, gourde, tote, coque):
        meta, tris, size = build()
        meta.update({'file': f"{meta['key']}.glb", 'provisional': True, 'triangles': tris, 'bytes': size})
        models.append(meta)
    doc = {
        'version': 1,
        'description': 'Modèles 3D provisoires (lot 5.4), générés par scripts/models3d/generate_models.py. '
        'Dimensions courantes du marché, à remplacer par celles de l\'atelier (A9, A10).',
        'material': 'impression',
        'models': models,
    }
    text = json.dumps(doc, ensure_ascii=False, indent=2) + '\n'
    for path in OUT_META:
        path.write_text(text, encoding='utf-8')
    print(f'{len(models)} modèles décrits dans models_3d.json')


if __name__ == '__main__':
    main()
