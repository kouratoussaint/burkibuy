"""Poids d'un APK du prototype 3D, par catégorie (taille compressée dans l'APK).

    python3 tool/apk_weights.py chemin/app.apk  # affiche un tableau Markdown

Les bibliothèques natives sont listées une par une : celles de Thermion/Filament
(libthermion_dart.so…) n'existent que dans la version arm64.
"""
import sys
import zipfile
from collections import defaultdict

apk = sys.argv[1]
groups = defaultdict(int)
native = defaultdict(int)
total = 0
with zipfile.ZipFile(apk) as z:
    for info in z.infolist():
        size = info.compress_size
        total += size
        name = info.filename
        if name.startswith('lib/'):
            native[name] += size
        elif name.startswith('assets/flutter_assets/packages/model_viewer_plus/'):
            groups['model-viewer (JavaScript web)'] += size
        elif name.endswith('tshirt.glb'):
            groups['modèle de mesure tshirt.glb'] += size
        elif name.endswith('.dex'):
            groups['code Java/Kotlin (classes*.dex)'] += size
        elif name.startswith('assets/flutter_assets/'):
            groups['autres ressources Flutter'] += size
        else:
            groups['autres (manifeste, ressources Android, signature)'] += size

mo = lambda b: f'{b / 1048576:.2f} Mo'
print(f'Fichier : `{apk.split("/")[-1]}` — **{mo(total)}** ({total} octets)\n')
print('| Élément | Poids compressé |')
print('| --- | --- |')
for name, size in sorted(native.items(), key=lambda kv: -kv[1]):
    print(f'| `{name}` | {mo(size)} |')
for name, size in sorted(groups.items(), key=lambda kv: -kv[1]):
    print(f'| {name} | {mo(size)} |')
print()
