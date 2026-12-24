# Propositions M13 (polices) et M14 (imports d'images) — 14/12/2026

Statut : **validé par le porteur de projet le 14/12/2026**, sans modification.

## M13 — Polices de l'éditeur

Critères : licence SIL Open Font License (OFL) qui autorise l'intégration dans l'application et l'impression commerciale ; accents français complets ; styles variés pour le textile ; poids modéré dans l'APK (environ 2 à 3 Mo au total). Licence de chaque fichier revérifiée à l'intégration ; fichiers et licences rangés comme Poppins et Inter (`assets/fonts`, `OFL-*.txt`). Les mêmes fichiers servent au rendu Flutter et au rendu de production TypeScript (ADR-009).

| Style | Police | Graisses proposées |
| --- | --- | --- |
| Moderne (Design System) | Poppins | 400, 600, 700, 800 |
| Moderne lisible | Montserrat | 400, 700, 800 |
| Condensée impact | Anton | 400 |
| Condensée titre | Bebas Neue | 400 |
| Condensée classique | Oswald | 400, 700 |
| Épaisse | Archivo Black | 400 |
| Élégante (serif) | Playfair Display | 400, 700 |
| Manuscrite fluide | Dancing Script | 400, 700 |
| Rétro | Pacifico | 400 |
| Rétro gras | Lobster | 400 |
| Écriture main | Caveat | 400, 700 |
| Bande dessinée | Bangers | 400 |
| Militaire / pochoir | Black Ops One | 400 |

- L'éditeur ne propose que les graisses disponibles pour chaque police.
- **Intégration (lot 4.3, 14/12/2026)** : fichiers officiels du dépôt google/fonts, **non modifiés** (Dancing Script et Lobster ont un nom réservé par leur licence : un fichier modifié, même allégé, devrait changer de nom). Montserrat, Oswald, Playfair Display, Dancing Script et Caveat sont des polices variables : un seul fichier par famille, graisse réglée par l'axe `wght`. Licences `apps/mobile/assets/fonts/OFL-*.txt`, accents français vérifiés dans chaque fichier. Poids ajouté : environ 3,2 Mo non compressés (Poppins ExtraBold compris).
- La liste est un paramètre : l'équipe pourra ajouter ou retirer une police plus tard (avec son fichier et sa licence).

## M14 — Images importées par les clients

| Règle | Proposition |
| --- | --- |
| Formats acceptés | JPEG, PNG (transparence conservée), WebP. Photo HEIC d'un téléphone convertie en JPEG avant l'envoi. SVG et PDF refusés au MVP (sécurité, rendu) |
| Taille maximale du fichier | 15 Mo |
| Dimensions | 300 px minimum sur le plus petit côté ; au-delà de 8 000 px, réduction à 8 000 px avant l'envoi (mémoire des téléphones modestes) |
| Nombre d'images | 10 par création |
| Original | Conservé tel quel dans `user-uploads` (Lot 07 §4) ; l'éditeur travaille sur une copie allégée |
| Netteté | Avertissement selon la résolution effective, **dès que l'atelier fournit le seuil de ses machines** (aucune valeur inventée) |

**Mise en œuvre (lot 4.4, 14/12/2026).**

- Le format est reconnu d'après les premiers octets du fichier, pas d'après son extension.
- Sans conversion ni réduction, l'original part tel quel (même empreinte SHA-256). Sinon : JPEG qualité 92, ou PNG pour une image pouvant être transparente.
- Copie allégée : 1 600 px au plus, PNG si transparence possible, sinon JPEG qualité 85.
- Chemins : `<client>/<asset>/original.<ext>` et `<client>/<asset>/apercu.<ext>` dans `user-uploads`. Un original enregistré ne peut être ni remplacé ni supprimé par le client.
- L'orientation des photos (EXIF) est appliquée par le décodeur au téléphone. L'original garde ses métadonnées : le rendu de production (lot 4.7) devra l'appliquer de la même façon.
- **Limite connue** : le serveur vérifie la taille réelle du fichier, les dimensions et le type déclarés, mais pas encore le contenu des octets. La vérification complète, par décodage côté serveur, se fera avec la préparation de production (Lot 07 §10). La revue humaine reste obligatoire avant fabrication.

### Logos de marques et contenus protégés

- À l'import, le client confirme : « Je détiens les droits sur cette image ou j'ai l'autorisation de l'utiliser » (case obligatoire).
- La revue humaine, déjà obligatoire avant fabrication, refuse avec motif les marques, logos de clubs, personnages et œuvres protégés sans autorisation, ainsi que les contenus interdits (haine, violence, nudité, contenus illégaux).
- Pas de détection automatique au MVP.
- Une clause des CGU reprend ces règles ; **rédaction et validation par un juriste** (questions J1 et J2 du rapport).
