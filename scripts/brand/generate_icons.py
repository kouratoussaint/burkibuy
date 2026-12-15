"""Icônes de l'application à partir du logo officiel (docs/brand/logo-officiel.png).

Règle du dossier : le logo n'est ni redessiné ni recoloré. On garde seulement le symbole (cercle orange, « m »,
point vert), pixels copiés tels quels (le texte « Mon Mood. » serait illisible à la taille d'une icône), posé sur
fond blanc (fond clair recommandé pour ce logo). Seule opération : redimensionnement.

Usage : python3 scripts/brand/generate_icons.py   (depuis la racine du dépôt)
"""
from pathlib import Path

import numpy as np
from PIL import Image
from scipy import ndimage

ROOT = Path(__file__).resolve().parents[2]
LOGO = ROOT / "docs/brand/logo-officiel.png"
RES = ROOT / "apps/mobile/android/app/src/main/res"
WHITE = (255, 255, 255, 255)


def symbol() -> Image.Image:
    """Symbole seul : composantes du logo situées au-dessus du texte, recadrées au plus juste."""
    im = Image.open(LOGO).convert("RGBA")
    a = np.array(im)
    mask = a[:, :, 3] > 8
    labels, n = ndimage.label(mask, structure=np.ones((3, 3)))
    keep = np.zeros_like(mask)
    for i, sl in enumerate(ndimage.find_objects(labels), start=1):
        # Le texte commence vers y = 775 ; une composante du symbole est centrée bien plus haut.
        cy = (sl[0].start + sl[0].stop) / 2
        if cy < 700:
            keep |= labels == i
    out = a.copy()
    out[~keep, 3] = 0
    ys, xs = np.where(keep)
    return Image.fromarray(out).crop((xs.min(), ys.min(), xs.max() + 1, ys.max() + 1))


def on_square(sym: Image.Image, size: int, fill: float, background=WHITE) -> Image.Image:
    """Symbole centré occupant `fill` (0..1) du côté d'un carré."""
    canvas = Image.new("RGBA", (size, size), background)
    scale = fill * size / max(sym.size)
    s = sym.resize((round(sym.width * scale), round(sym.height * scale)), Image.LANCZOS)
    canvas.alpha_composite(s, ((size - s.width) // 2, (size - s.height) // 2))
    return canvas


def main() -> None:
    sym = symbol()
    sym.save(ROOT / "docs/brand/symbole.png", optimize=False)
    densities = {"mdpi": 1, "hdpi": 1.5, "xhdpi": 2, "xxhdpi": 3, "xxxhdpi": 4}
    for name, d in densities.items():
        folder = RES / f"mipmap-{name}"
        folder.mkdir(exist_ok=True)
        # Icône classique (Android 7 et moins) : 48 dp, carré blanc, symbole sur 80 %.
        on_square(sym, round(48 * d), 0.80).convert("RGB").save(folder / "ic_launcher.png")
        # Icône adaptative (Android 8+) : premier plan 108 dp, symbole dans la zone sûre (cercle de 66 dp).
        on_square(sym, round(108 * d), 0.63, background=(0, 0, 0, 0)).save(folder / "ic_launcher_foreground.png")
    anydpi = RES / "mipmap-anydpi-v26"
    anydpi.mkdir(exist_ok=True)
    (anydpi / "ic_launcher.xml").write_text(
        '<?xml version="1.0" encoding="utf-8"?>\n'
        '<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">\n'
        '    <background android:drawable="@color/ic_launcher_background"/>\n'
        '    <foreground android:drawable="@mipmap/ic_launcher_foreground"/>\n'
        "</adaptive-icon>\n",
        encoding="utf-8",
    )
    (RES / "values/ic_launcher_background.xml").write_text(
        '<?xml version="1.0" encoding="utf-8"?>\n<resources>\n'
        '    <color name="ic_launcher_background">#FFFFFF</color>\n</resources>\n',
        encoding="utf-8",
    )
    # Fiche Google Play (512 px) et favicon de l'admin Web.
    on_square(sym, 512, 0.80).convert("RGB").save(ROOT / "docs/brand/icone-512.png")
    web = ROOT / "apps/admin_web/public"
    web.mkdir(exist_ok=True)
    on_square(sym, 512, 0.84).save(web / "icon-512.png")
    on_square(sym, 180, 0.84).convert("RGB").save(web / "apple-touch-icon.png")
    on_square(sym, 48, 0.92).save(web / "favicon.png")


if __name__ == "__main__":
    main()
