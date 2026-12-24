# Jalon 5 — Prototype 3D : plan

Référence : rapport de phase 1 §6.6 (protocole), ADR-004, arbitrage D11. Durée prévue : 2 à 3 semaines.
Sortie du jalon : **ta décision** sur le moteur 3D, à partir des mesures (rien n'est intégré à l'application MON MOOD. avant).

| Lot | Contenu | Dépend de |
| --- | --- | --- |
| 5.1 | Application de mesure séparée (`apps/proto_3d`) : model_viewer_plus et Thermion dans les mêmes conditions, modèle de mesure, résultats copiables ; APK publiés à part | — |
| 5.2 | Mesures sur les deux téléphones de référence (Galaxy S22 Ultra, Itel 32 Go) et lecture des résultats ; seuils d'acceptation fixés avec toi | Toi : installation et mesures (S22 fait ; Itel à faire, model_viewer_plus seulement) |
| 5.3 | Décision ADR-004 (model_viewer_plus, Thermion ou repli 2D seul) | Toi : choix |
| 5.4 | Intégration de model_viewer_plus derrière « Aperçu 3D », avec 5 modèles **provisoires** générés (tee-shirt, mug, gourde, tote bag, coque) choisis par l'admin ; repli 2D conservé | 5.3 |
| 5.5 | Dépôt des vrais modèles GLB de l'atelier par l'admin (stockage, contrôle du fichier, faces) | Modèles réels (**A10**) |
| 5.6 | Position de chaque zone sur sa face (preview_box), réglée dans l'admin Android et Web, utilisée par l'aperçu 3D | Un modèle 3D associé au produit |
| 5.7 | Clôture : crédit des modèles 3D (licences), rapport du jalon | — |

Le modèle 3D réel des articles (A10) n'est pas inventé : le prototype utilise un tee-shirt **généré** pour la mesure,
clairement signalé comme tel. Les seuils d'acceptation (images par seconde, mémoire, délai) ne sont pas fixés
d'avance (§6.6) : on les choisit ensemble au vu des mesures.

## Lot 5.1 — ce qui est mesuré et comment

| Mesure du protocole | Méthode dans le prototype |
| --- | --- |
| Temps de chargement | De l'ouverture de l'écran à la 2ᵉ image dessinée après chargement du modèle (création de la WebView ou du moteur Filament incluse) |
| Fluidité en rotation | Rotation automatique 90°/s pendant 15 s. model_viewer_plus : images comptées par `requestAnimationFrame` dans la WebView. Thermion : images Flutter (la vue Thermion est une texture composée par Flutter). Images/s et pire image (ms) |
| Mémoire maximale | Mémoire du processus (RSS, RSS max) et baisse de la mémoire disponible de l'appareil (`/proc/meminfo`) : la WebView dessine dans un autre processus, seule la seconde mesure la voit |
| Poids ajouté à l'APK | Calculé à chaque build (`tool/apk_weights.py`) : bibliothèques natives une par une, JavaScript de model-viewer, code ; publié avec les APK (`poids-apk.md`) |
| Délai de synchronisation 2D → 3D | 10 essais : production de l'image du dessin (Canvas Flutter, 2048 × 1024 ou 1024 × 512) puis application jusqu'à l'affichage (2 images dessinées). model_viewer_plus reçoit un PNG (URL data:) ; Thermion reçoit des pixels RGBA bruts (sans PNG) : chaque moteur par son chemin le plus direct |
| Compatibilité 32 bits | Deux APK : arm64 (les deux moteurs) et arm32 (model_viewer_plus seul, Thermion n'ayant pas de bibliothèque 32 bits). L'écran d'accueil affiche l'ABI réelle du processus |
| Stabilité sur 30 minutes | Mode « Endurance » : cycles de 20 s de rotation + 1 synchronisation, relevé mémoire à chaque cycle, écran maintenu allumé ; progression écrite à chaque cycle, une session coupée (plantage) est signalée « interrompue » au lancement suivant |

Tous les résultats restent sur le téléphone et se copient en JSON (« Copier les résultats ») pour être collés dans la discussion.

## Avancement

| Lot | État |
| --- | --- |
| 5.7 | Fait (15/12/2026) : crédit des modèles (colonne `credit`, lu dans le GLB), écran « Crédits », rapport `JALON_05_RAPPORT.md` |
| 5.6 | Fait (15/12/2026) : éditeur de position (aperçu à l'échelle de la face, glisser au doigt, curseurs, retour à la position par défaut), mêmes règles Android/Web (zone gardée sur la face, sauf tour complet) |
| 5.5 | Fait (14/12/2026) : bucket `models-3d`, colonnes fichier/disposition de `product_3d_models` (fichier existant, dossier du produit, faces validées ; 13 tests), contrôle du GLB et dépôt dans l'admin Web et Android (mêmes règles, demandé le 14/12), aperçu client depuis le fichier |
| 5.4 | Fait (14/12/2026) : table `product_3d_models` (zones.manage, 13 tests), modèles provisoires `apps/mobile/assets/models_3d` (≈ 0,7 Mo), aperçu 3D client avec texture de la création à l'échelle, choix du modèle dans l'admin Android et Web, Java 21. Détail : `docs/architecture/MODELES_3D.md` |
| 5.3 | Fait (14/12/2026) : **model_viewer_plus retenu** (ADR-004 accepté), sur la base des mesures du S22 Ultra |
| 5.1 | Fait (14/12/2026) : `apps/proto_3d`, modèle de mesure `assets/tshirt.glb` (17 438 triangles, 384 Ko, UV avant/dos), workflow `proto-3d` (tests + 2 APK + poids), 6 tests. APK : arm64 22,7 Mo, arm32 14,6 Mo |

## Premiers constats (build du 14/12/2026, avant mesures sur téléphone)

| Constat | Détail |
| --- | --- |
| Poids ajouté par Thermion | ≈ 5,5 Mo compressés (`libthermion_dart.so`, arm64 seulement) |
| Poids ajouté par model_viewer_plus | ≈ 0,25 Mo (JavaScript de model-viewer) ; la WebView est celle du téléphone (mise à jour par le Play Store, version relevée dans les résultats) |
| Intégration Thermion | `thermion_flutter` 0.8.0 compile contre Android 33 : il a fallu forcer le SDK 36 pour les bibliothèques (`android/build.gradle.kts`). Projet jeune, à surveiller |
| Build | Java 21 nécessaire (le lint de `webview_flutter_android` échoue en Java 17) ; à reporter dans le workflow de l'application si model_viewer_plus est retenu |

## Mesures reçues

### Galaxy S22 Ultra (SM-S908U1, Snapdragon, Android 16, arm64, écran 120 Hz) — 14/12/2026, texture 2048 × 1024

Endurance 30 min sur chaque moteur (model_viewer_plus à 16 h 05, Thermion à 16 h 58).

| Mesure | model_viewer_plus | Thermion |
| --- | --- | --- |
| Endurance 30 min | Terminée : 88 cycles, 0 erreur | Terminée : 87 cycles, 0 erreur |
| Fluidité, régime établi (images/s, max 120) | ≈ 109 (116 au début) | ≈ 118 |
| Creux de fluidité | 59–80 vers 3,5 et 19 min | 68–90 surtout après 25 min (chauffe probable) |
| Pire image habituelle | 25 ms | 17 ms |
| Synchronisation 2D → 3D, régime établi | ≈ 430 ms (262 ms au début, montée en 4 min) ; pics 790–810 ms | ≈ 70 ms ; pics 120–170 ms |
| Mémoire de l'application (RSS) | 240–280 Mo, sans dérive | 205–257 Mo, sans dérive (−10,6 Mo) |
| Mémoire disponible du téléphone | Stable (3,8–4,2 Go) | Stable (3,8–4,2 Go) |
| Temps de chargement | Non mesuré (défaut du banc) | Non mesuré (défaut du banc) |

Cycle écarté : le 1ᵉʳ cycle de Thermion (58 images/s, synchronisation 52,8 s) n'est pas représentatif ; une synchronisation
attend que l'image s'affiche, ce qui n'arrive pas quand l'application est en arrière-plan (hypothèse : sortie de
l'application au début). Une première tentative de Thermion (16 h 37) s'était arrêtée après 1 cycle sans erreur
enregistrée.

#### 2ᵉ série S22 Ultra (14/12/2026, 18 h 30 – 19 h 37), banc corrigé

| Mesure (médianes sur 30 min) | model_viewer_plus | Thermion |
| --- | --- | --- |
| Endurance | 88 cycles, 0 erreur, 0 passage en arrière-plan | 90 cycles, 0 erreur, 0 passage en arrière-plan |
| Images/s (max 120) | 98,4 (117 au début, ≈ 95 après 16 min) | 116,9 (stable de bout en bout) |
| Pire image | 25,2 ms | 16,8 ms |
| Synchronisation 2D → 3D | 416,7 ms | 63,7 ms |
| Mémoire de l'application (RSS) | 257 Mo | 325 Mo, mais mesuré après model_viewer_plus dans le même processus (seul : 205–257 Mo, 1ʳᵉ série) |
| Mémoire disponible du téléphone | Stable | Stable |
| Chargement (1ʳᵉ ouverture du moteur dans le processus, d'après l'ordre des sessions) | 908 ms | 207 ms |

Arrêts de Thermion : deux sessions se sont arrêtées au 1ᵉʳ cycle (16 h 37 et 18 h 24, étape « rotation, cycle 1 »),
sans erreur Dart. Le banc ne savait pas encore si l'application était à l'écran à ce moment-là : il l'enregistre
désormais (premier plan / arrière-plan, écrit dès le chargement du moteur), ce qui distingue une fermeture d'un
plantage natif. Il indique aussi si le chargement est à froid (1ʳᵉ ouverture du moteur depuis le lancement) ou à chaud.

Défauts du banc corrigés : le chronomètre de chargement et le relevé mémoire « avant » étaient créés à la première
utilisation au lieu de l'ouverture de l'écran (chargement = 0 ms ou durée de toute la session) ; les passages en
arrière-plan sont maintenant comptés, les cycles concernés marqués et exclus des médianes ; l'étape en cours et les
erreurs Dart sont enregistrées pour expliquer une session interrompue.
