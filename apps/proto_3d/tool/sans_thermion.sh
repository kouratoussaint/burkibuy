#!/usr/bin/env bash
# Prépare la variante sans Thermion, À LANCER SUR UNE COPIE (CI) :
#  - APK 32 bits (armeabi-v7a) : Thermion n'a pas de bibliothèque native 32 bits ;
#  - tests : `flutter test` compilerait sinon Thermion pour Linux (bibliothèques graphiques absentes).
# Les tests ne portent que sur le banc de mesure (lib/harness), identique dans les deux variantes.
set -euo pipefail
cd "$(dirname "$0")/.."
sed -i '/^  thermion_flutter:/d' pubspec.yaml
cp lib/engines/thermion_entry_stub.dart lib/engines/thermion_entry.dart
rm lib/engines/thermion_engine.dart
echo "Variante sans Thermion prête."
