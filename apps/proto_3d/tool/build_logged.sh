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
excerpt=$(grep -inE "error|exception|what went wrong|failed|unsupported|not found|cannot" "$log" \
  | grep -viE "^\s*[0-9]+:\s*$|warning" | tail -60 | cut -c1-400)
# Annotation multi-ligne : retours à la ligne encodés %0A.
printf '::error title=Build %s::%s\n' "$name" "$(printf '%s' "$excerpt" | sed ':a;N;$!ba;s/%/%25/g;s/\r//g;s/\n/%0A/g')"
exit 1
