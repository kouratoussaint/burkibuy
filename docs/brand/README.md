# Logo officiel MON MOOD.

- Fichier de référence : `logo-officiel.png` (PNG 1536 × 1024, **fond transparent**), reçu du porteur de projet le 13/12/2026 à 23 h ; il remplace la version à fond blanc reçue le même jour (historique Git).
- Empreinte SHA-256 : `a4dc9e5eaea970d415345d65dbcddc8370abc0341dd2d5b32e1d2544b6e8eb19`.
- Copies **identiques octet pour octet** : `apps/mobile/assets/brand/logo.png`, `apps/admin_web/src/assets/brand/logo.png` (vérifié par `logo_test.dart`).
- `logo-email.png` : même image **seulement redimensionnée** (468 px de large, soit 156 px affichés × 3 pour les écrans haute densité) pour alléger les e-mails (le fichier de référence pèse 1,2 Mo).
  Copie identique `apps/admin_web/public/email/logo.png`, publiée avec la console : en tête des e-mails à l'administrateur (ME2, D92).
- Règle du dossier : le logo n'est ni redessiné, ni recoloré, ni recadré.

- `logo-fond-blanc.png` : version à fond blanc reçue le 13/12/2026 à 22 h (même dessin), gardée telle quelle.
  Utilisée sur les reçus PDF (choix du porteur de projet le 16/12/2026, D67). Copies identiques :
  `apps/admin_web/src/assets/brand/logo-fond-blanc.png`, `apps/mobile/assets/brand/logo-fond-blanc.png`.
- `logo-recu-email.png` : `logo-fond-blanc.png` **seulement redimensionné** (480 × 320) pour le reçu PDF joint à l'e-mail
  « Paiement reçu » (D96) : le PDF passe d'environ 4,7 Mo à moins de 0,5 Mo. Copie identique
  `apps/admin_web/public/email/logo-recu.png`, publiée avec la console et lue par l'expéditeur des e-mails.

## Usage

- Fond clair : logo affiché directement.
- Fond sombre : le « m » et « Mon » (bleu nuit) deviennent illisibles ; le logo est posé sur une tuile blanche.

## Icônes (15/12/2026, à la demande du porteur de projet)

- `symbole.png` : le symbole seul (cercle orange, « m », point vert) **extrait** du logo officiel, pixels copiés tels
  quels (le texte « Mon Mood. » serait illisible à la taille d'une icône). Aucune retouche ni recoloration.
- Icône Android : classique (carré blanc, mipmap-*/ic_launcher.png) et adaptative Android 8+ (fond blanc,
  premier plan ic_launcher_foreground.png) ; `icone-512.png` pour la fiche Google Play ; favicon et icône iPhone de
  l'admin Web (`apps/admin_web/public`).
- Tout est produit par `python3 scripts/brand/generate_icons.py` : quand une nouvelle version du logo est reçue,
  remplacer `logo-officiel.png` (et ses copies) puis relancer le script.

## À fournir plus tard

- Nouvelle version du logo (demandée le 15/12/2026, fichier non reçu).
- Éventuellement, une version claire pour fond sombre.
