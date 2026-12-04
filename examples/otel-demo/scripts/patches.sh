#!/usr/bin/env bash
# Write patches/*.patch from the edits in upstream/ (the OTel Demo 3.1.0 checkout):
# one patch per component. Run it after changing anything under upstream/src.
set -euo pipefail
HERE="$(cd "$(dirname "$0")/.." && pwd)"
UP="$HERE/upstream"
git -C "$UP" add -N -- src   # new files show up in the diff
git -C "$UP" diff -- src/frontend src/frontend-proxy > "$HERE/patches/frontend.patch"
git -C "$UP" diff -- src/react-native-app > "$HERE/patches/react-native-app.patch"
git -C "$UP" diff -- src/load-generator > "$HERE/patches/load-generator.patch"
wc -l "$HERE"/patches/*.patch
