#!/usr/bin/env bash
# Build and run the OTel Demo's React Native app, on @ouo11y/react-native, in the iOS Simulator.
#
#   scripts/mobile.sh ios [--device <simulator name or UDID>]
#
# Needs the shop running (scripts/shop.sh up): the app talks to http://localhost:8080 (API and
# the /ouo telemetry path). Builds a Release configuration so no Metro server is needed and
# session replay records (it does not in Expo Go). The Android emulator works the same way with
# `npx expo run:android --variant release` in upstream/src/react-native-app (10.0.2.2 is the host).
set -euo pipefail
HERE="$(cd "$(dirname "$0")/.." && pwd)"
APP="$HERE/upstream/src/react-native-app"
platform="${1:-ios}"; shift || true
DEVICE=""
while [[ $# -gt 0 ]]; do
  case "$1" in
    --device) DEVICE="$2"; shift 2 ;;
    *) echo "unknown flag $1" >&2; exit 2 ;;
  esac
done
[[ "$platform" == ios ]] || { sed -n '2,9p' "$0"; exit 2; }
[[ -d "$APP" ]] || { echo "run scripts/shop.sh up first (it fetches and patches upstream/)" >&2; exit 1; }

# CocoaPods fails with "Unicode Normalization not appropriate for ASCII-8BIT" without a UTF-8 locale.
export LANG=en_US.UTF-8 LC_ALL=en_US.UTF-8 CI=1 EXPO_PUBLIC_FRONTEND_PROXY_PORT=8080
cd "$APP"
npm ci --no-audit --no-fund
npx expo prebuild --clean --platform ios
npx expo run:ios --configuration Release --no-bundler ${DEVICE:+--device "$DEVICE"}
