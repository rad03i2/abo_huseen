#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
dart format --output=none --set-exit-if-changed apps/*/{lib,test} packages integration_test
dart analyze
npm test
(cd supabase/functions/sijil && ../../../node_modules/.bin/deno check --node-modules-dir=none index.ts)
for folder in packages/data apps/manager apps/worker; do
  (cd "$folder" && flutter test --no-pub -r expanded)
done
