# Marque BurkiBuy

- Source : `logo-source.webp` (800 × 356, fond transparent), reçu du porteur de projet le 24/12/2026 : sac aux couleurs
  rouge, jaune et vert, main qui appuie, mot « BurKiBuy ». Il sert à la fois de logo et d'icône (B0).
- `logo-officiel.png` (768 × 512, transparent) : logo complet recadré et centré, sans retouche. Copie identique :
  `apps/mobile/assets/brand/logo.png`, `apps/admin_web/src/assets/brand/logo.png`.
- `logo-fond-blanc.png` : même logo sur fond blanc (reçus PDF). Copies identiques dans `apps/*/assets/brand/`.
- `logo-email.png` (468 × 312) et `logo-recu-email.png` (480 × 320) : en-tête des e-mails et reçu joint à l'e-mail.
- `symbole.png` : le sac et la main **sans le texte** (illisible à la taille d'une icône). Les lettres qui traversent le
  sac sont effacées et son bord droit est prolongé avec ses propres pixels ; aucune recoloration.
- Icônes : Android classique et adaptative (fond blanc), `icone-512.png` pour Google Play, favicon et icônes Web.
- Tout est produit par `python3 scripts/brand/generate_icons.py` ; pour un nouveau logo, remplacer
  `logo-source.webp` puis relancer le script.

## Couleurs (provisoires, tirées du logo, B0)

| Rôle | Couleur |
| --- | --- |
| Principale (boutons, liens) | vert du sac `#306E35`, texte blanc dessus |
| Rouge (remises, alertes de prix) | `#CA0B0B` |
| Jaune (étoiles des notes) | `#EDC307` |
| Bleu (accent) | `#2F53C3` |
| Texte | `#111827` |

Source unique : `packages/design_tokens/tokens.json`, puis `node scripts/generate-tokens.mjs`.

## À fournir

- Version du logo en plus grande taille (l'actuelle fait 800 px de large).
- Version pour fond sombre, si besoin.
- Slogan définitif (provisoire : « Les boutiques du Burkina, au même endroit. »).
