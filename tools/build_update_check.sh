#!/usr/bin/env bash
# Standalone instrumentation for CI emulators. No production keys or debug builds of the apps.
set -euo pipefail
tools="${BUILD_TOOLS:-$ANDROID_HOME/build-tools/36.0.0}"
android="${ANDROID_JAR:-$ANDROID_HOME/platforms/android-36/android.jar}"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
mkdir "$work/assets"
cp "$1"/sijil-{manager,worker}.apk "$work/assets/"
kotlinc -classpath "$android" packages/design_system/android/{PinStore,UpdateTransfer,SijilUpdater,ApkShare,NoticeDelivery,SijilRuntime,LocalWork}.kt \
  tests/android/update/CheckUpgrade.kt -include-runtime -d "$work/check.jar"
"$tools/d8" --min-api 24 --lib "$android" --output "$work" "$work/check.jar"
"$tools/aapt" package -f -I "$android" -M tests/android/update/AndroidManifest.xml -F "$work/raw.apk"
(cd "$work" && zip -q -0 raw.apk classes.dex assets/*.apk)
"$tools/zipalign" -f 4 "$work/raw.apk" "$work/aligned.apk"
keytool -genkeypair -alias test -keystore "$work/test.p12" -storepass ephemeral -keypass ephemeral \
  -keyalg RSA -dname CN=Emulator -validity 2 >/dev/null
"$tools/apksigner" sign --ks "$work/test.p12" --ks-pass pass:ephemeral --out "$2" "$work/aligned.apk"
