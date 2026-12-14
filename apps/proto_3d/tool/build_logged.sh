#!/usr/bin/env bash
# flutter build apk avec journal ; en cas d'échec, les lignes d'erreur sont remontées dans une
# annotation GitHub (lisible sans connexion, contrairement aux journaux de job).
# Usage : bash tool/build_logged.sh <nom> <arguments de flutter build apk…>
set -uo pipefail
name="$1"; shift
log="${RUNNER_TEMP:-/tmp}/build-$name.log"
if flutter build apk "$@" 2>&1 | tee "$log"; then
  exit 0
fi
# Bloc « What went wrong » de Gradle en entier, sinon les lignes d'erreur.
excerpt=$(awk '/What went wrong/{on=1} /^\* Try:/{on=0} on' "$log" | head -80 | cut -c1-400)
if [ -z "$excerpt" ]; then
  excerpt=$(grep -iE "error|exception|failed|unsupported|not found|cannot" "$log" | grep -vi warning | tail -60 | cut -c1-400)
fi
# Annotation multi-ligne : retours à la ligne encodés %0A.
printf '::error title=Build %s::%s\n' "$name" "$(printf '%s' "$excerpt" | sed ':a;N;$!ba;s/%/%25/g;s/\r//g;s/\n/%0A/g')"
exit 1
