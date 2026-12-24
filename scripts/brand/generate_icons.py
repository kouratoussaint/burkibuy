#!/usr/bin/env python3
"""Logos et icônes BurkiBuy (B0, 24/12/2026), produits depuis docs/brand/logo-source.webp (logo reçu le 24/12/2026).

- Logo complet (sac, main, « BurKiBuy ») : écrans, en-têtes, e-mails, reçus. Recadré au contenu puis centré, sans
  retouche ni recoloration.
- Symbole (sac et main, sans le texte, illisible à la taille d'une icône) : icônes Android, favicon et icônes Web.
  Les lettres qui traversent le sac sont effacées et le bord droit du sac est prolongé avec ses propres pixels.

Relancer après tout nouveau logo : python3 scripts/brand/generate_icons.py
"""
from pathlib import Path

import numpy as np
from PIL import Image

ROOT = Path(__file__).resolve().parents[2]
SRC = ROOT / 'docs/brand/logo-source.webp'
WHITE = (255, 255, 255)


def symbol(src: Image.Image) -> Image.Image:
    c = np.array(src.crop((140, 0, 400, 356)))
    c[137:201, 78:260] = 0  # lettres « Bur » qui traversent le sac
    seg = c[95:131, 170:196].copy()  # bord droit du sac, partie droite
    for y in range(131, 300):
        row = c[y, 170:196]
        empty = row[:, 3] < 60
        row[empty] = seg[(y - 131) % 36][empty]
        c[y, 170:196] = row
    im = Image.fromarray(c)
    return im.crop(im.getbbox())


def fit(img: Image.Image, w: int, h: int, pad: float, bg=None) -> Image.Image:
    k = min(w * (1 - 2 * pad) / img.width, h * (1 - 2 * pad) / img.height)
    im = img.resize((max(1, round(img.width * k)), max(1, round(img.height * k))), Image.LANCZOS)
    base = Image.new('RGBA', (w, h), (255, 255, 255, 0) if bg is None else bg + (255,))
    base.alpha_composite(im, ((w - im.width) // 2, (h - im.height) // 2))
    return base if bg is None else base.convert('RGB')


def main() -> None:
    src = Image.open(SRC).convert('RGBA')
    logo = src.crop(src.getbbox())
    sym = symbol(src)
    out = {
        'docs/brand/logo-officiel.png': fit(logo, 768, 512, 0.04),
        'docs/brand/logo-fond-blanc.png': fit(logo, 768, 512, 0.06, WHITE),
        'docs/brand/logo-email.png': fit(logo, 468, 312, 0.04),
        'docs/brand/logo-recu-email.png': fit(logo, 480, 320, 0.06, WHITE),
        'docs/brand/symbole.png': sym,
        'docs/brand/icone-512.png': fit(sym, 512, 512, 0.12, WHITE),
        'apps/admin_web/public/icon-512.png': fit(sym, 512, 512, 0.12, WHITE).convert('RGBA'),
        'apps/admin_web/public/apple-touch-icon.png': fit(sym, 180, 180, 0.12, WHITE),
        'apps/admin_web/public/favicon.png': fit(sym, 48, 48, 0.06, WHITE).convert('RGBA'),
    }
    for d, px in {'mdpi': 48, 'hdpi': 72, 'xhdpi': 96, 'xxhdpi': 144, 'xxxhdpi': 192}.items():
        res = f'apps/mobile/android/app/src/main/res/mipmap-{d}'
        out[f'{res}/ic_launcher.png'] = fit(sym, px, px, 0.12, WHITE)
        out[f'{res}/ic_launcher_foreground.png'] = fit(sym, px * 108 // 48, px * 108 // 48, 0.22)
    for rel, im in out.items():
        im.save(ROOT / rel)
    # Copies identiques octet pour octet (vérifiées par logo_test.dart).
    for a, b in [('docs/brand/logo-officiel.png', 'apps/mobile/assets/brand/logo.png'),
                 ('docs/brand/logo-officiel.png', 'apps/admin_web/src/assets/brand/logo.png'),
                 ('docs/brand/logo-fond-blanc.png', 'apps/mobile/assets/brand/logo-fond-blanc.png'),
                 ('docs/brand/logo-fond-blanc.png', 'apps/admin_web/src/assets/brand/logo-fond-blanc.png'),
                 ('docs/brand/logo-email.png', 'apps/admin_web/public/email/logo.png'),
                 ('docs/brand/logo-recu-email.png', 'apps/admin_web/public/email/logo-recu.png')]:
        (ROOT / b).write_bytes((ROOT / a).read_bytes())
    print(f'{len(out)} images et 6 copies générées.')


if __name__ == '__main__':
    main()
