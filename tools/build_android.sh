#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
flutter pub get --enforce-lockfile
mkdir -p build
for role in manager worker; do
  (
    cd "apps/$role"
    flutter build apk --release --no-pub --target-platform android-arm64 --dart-define=APP_MODE=DEMO --dart-define="DEMO_API_URL=${DEMO_API_URL:-http://127.0.0.1:8787/}"
    cp build/app/outputs/flutter-apk/app-release.apk "../../build/sijil-$role-arm64.apk"
  )
done
