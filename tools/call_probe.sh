#!/usr/bin/env bash
# Only for CI. Extract release code into a local test app with an ephemeral key.
set -euo pipefail
apk="$(realpath "$1")"
tools="$ANDROID_HOME/build-tools/36.0.0"
android="$ANDROID_HOME/platforms/android-36/android.jar"
dir="$(mktemp -d)"
trap 'rm -rf "$dir"' EXIT
mkdir -p "$dir"/{dex,assets}
javac --release 8 -classpath "$android" -d "$dir" tests/android/call/Probe.java
"$tools/d8" --min-api 24 --lib "$android" --output "$dir/dex" "$dir"/iq/sijil/callcheck/*.class
"$tools/aapt" package -f -I "$android" -M tests/android/call/AndroidManifest.xml -F "$dir/raw.apk"
cd "$dir"
unzip -qo "$apk" 'classes*.dex' lib/x86_64/libjingle_peerconnection_so.so
count=$(find . -maxdepth 1 -name 'classes*.dex'|wc -l)
cp dex/classes.dex "classes$((count+1)).dex"
# One second of diagnostic silence followed by one second of test tone.
ffmpeg -loglevel error -f lavfi -i "aevalsrc=if(lt(t\\,1)\\,0\\,0.5*sin(2*PI*440*t)):s=44100:d=2" -c:a aac assets/levels.m4a
zip -q raw.apk classes*.dex lib/x86_64/*.so assets/levels.m4a
"$tools/zipalign" -f 4 raw.apk aligned.apk
keytool -genkeypair -alias probe -keystore test.p12 -storepass ephemeral -keypass ephemeral -keyalg RSA -dname CN=Emulator -validity 2 >/dev/null
"$tools/apksigner" sign --ks test.p12 --ks-pass pass:ephemeral --out probe.apk aligned.apk
adb install probe.apk
adb shell pm grant iq.sijil.callcheck android.permission.RECORD_AUDIO
adb shell pm grant iq.sijil.callcheck android.permission.CAMERA
if [[ "$(adb shell getprop ro.build.version.sdk | tr -d '\r')" -ge 33 ]]; then
  adb shell pm grant iq.sijil.callcheck android.permission.POST_NOTIFICATIONS
fi
adb logcat -c
adb shell am start -W -n iq.sijil.callcheck/.Probe
for n in {1..120}; do
  sleep 1
  adb logcat -d -s CallProbe:I > probe.log
  if grep -Fq 'E CallProbe' probe.log || ! adb shell pidof iq.sijil.callcheck >/dev/null; then
    cat probe.log
    adb logcat -d -b crash | tail -100
    exit 1
  fi
  if grep -F 'verified voice, video offer, restart, decoded levels and incoming call decline' probe.log; then
    grep -F "verified camera toggle" probe.log
    grep -F "verified peer failure isolation" probe.log
    grep -F "verified repeated two-way" probe.log
    grep -F "verified background voice service" probe.log
    adb uninstall iq.sijil.callcheck
    exit 0
  fi
done
cat probe.log
exit 1
