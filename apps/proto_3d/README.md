# BurkiBuy — prototype 3D (jalon 5, lot 5.1)

Outil de **mesure interne**, séparé de l'application BurkiBuy. Il compare les candidats moteur 3D
de l'ADR-004 dans les mêmes conditions (protocole §6.6) :

- **model_viewer_plus** : composant web `<model-viewer>` dans une WebView Android ;
- **Thermion** : moteur Filament natif (Android arm64 uniquement).

Le tee-shirt affiché est un **modèle de mesure généré** (`tool/generate_tshirt.py`), pas le visuel
final : le modèle réel des articles dépend de l'atelier (question A10). L'interface est volontairement
neutre : ce n'est pas l'interface BurkiBuy

Méthodes de mesure : `docs/operations/JALON_05_PLAN.md`.

## Structure

| Chemin | Rôle |
| --- | --- |
| `lib/engines/` | Un fichier par moteur, interface commune `EngineController` |
| `lib/harness/` | Protocole (mesure complète, endurance), texture de dessin, mémoire, résultats |
| `lib/engines/thermion_entry*.dart` | Thermion présent (arm64) ou remplacé par un écran vide (arm32, tests) |
| `tool/generate_tshirt.py` | Génère `assets/tshirt.glb` (avant sur la moitié gauche de la texture, dos à droite) |
| `tool/sans_thermion.sh` | Prépare la variante sans Thermion (CI uniquement, modifie les fichiers) |
| `tool/apk_weights.py` | Poids d'un APK par élément |

## Commandes

```bash
flutter pub get && flutter analyze          # version complète
# Tests : sur une copie, variante sans Thermion (flutter test compilerait Thermion pour Linux)
bash tool/sans_thermion.sh && flutter pub get && flutter test
python3 tool/generate_tshirt.py             # trimesh, triangle, shapely
```

APK : push sur `build/proto-3d` → release publique `proto-3d`
(`BURKIBUY-proto3d-arm64.apk`, `BURKIBUY-proto3d-arm32.apk`, `poids-apk.md`). Aucune variable
d'environnement ni secret Supabase : le prototype ne se connecte à rien. Signature : clé fixe BurkiBuy.
si les secrets `ANDROID_*` sont présents.
