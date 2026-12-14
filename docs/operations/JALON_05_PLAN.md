# Jalon 5 — Prototype 3D : plan

Référence : rapport de phase 1 §6.6 (protocole), ADR-004, arbitrage D11. Durée prévue : 2 à 3 semaines.
Sortie du jalon : **ta décision** sur le moteur 3D, à partir des mesures (rien n'est intégré à l'application MON MOOD. avant).

| Lot | Contenu | Dépend de |
| --- | --- | --- |
| 5.1 | Application de mesure séparée (`apps/proto_3d`) : model_viewer_plus et Thermion dans les mêmes conditions, modèle de mesure, résultats copiables ; APK publiés à part | — |
| 5.2 | Mesures sur les deux téléphones de référence (Galaxy S22 Ultra, Itel 32 Go) et lecture des résultats ; seuils d'acceptation fixés avec toi | Toi : installation et mesures |
| 5.3 | Décision ADR-004 (model_viewer_plus, Thermion ou repli 2D seul) | Toi : choix |
| 5.4 | Intégration du moteur retenu derrière « Aperçu 3D » (le repli 2D reste pour les appareils non compatibles), ou confirmation du repli 2D | 5.3 ; modèle 3D réel des articles (**A10**) |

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
| 5.1 | Fait (14/12/2026) : `apps/proto_3d`, modèle de mesure `assets/tshirt.glb` (17 438 triangles, 384 Ko, UV avant/dos), workflow `proto-3d` (tests + 2 APK + poids), 6 tests. APK : arm64 22,7 Mo, arm32 14,6 Mo |

## Premiers constats (build du 14/12/2026, avant mesures sur téléphone)

| Constat | Détail |
| --- | --- |
| Poids ajouté par Thermion | ≈ 5,5 Mo compressés (`libthermion_dart.so`, arm64 seulement) |
| Poids ajouté par model_viewer_plus | ≈ 0,25 Mo (JavaScript de model-viewer) ; la WebView est celle du téléphone (mise à jour par le Play Store, version relevée dans les résultats) |
| Intégration Thermion | `thermion_flutter` 0.8.0 compile contre Android 33 : il a fallu forcer le SDK 36 pour les bibliothèques (`android/build.gradle.kts`). Projet jeune, à surveiller |
| Build | Java 21 nécessaire (le lint de `webview_flutter_android` échoue en Java 17) ; à reporter dans le workflow de l'application si model_viewer_plus est retenu |
