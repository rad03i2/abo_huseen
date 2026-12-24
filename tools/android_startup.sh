#!/usr/bin/env bash
# Run on an isolated, freshly created CI emulator. No logins or backend writes.
set -euo pipefail
api="${1:?provide an Android API level}"
image="system-images;android-$api;google_apis;x86_64"
export PATH="$ANDROID_HOME/emulator:$ANDROID_HOME/platform-tools:$ANDROID_HOME/cmdline-tools/latest/bin:$PATH"
sudo chgrp "$(id -gn)" /dev/kvm
sudo chmod g+rw /dev/kvm
sdkmanager --install "platform-tools" "emulator" "$image" >/dev/null
# avdmanager and emulator may default to different user directories on CI.
export ANDROID_USER_HOME="$RUNNER_TEMP/android-user"
export ANDROID_AVD_HOME="$ANDROID_USER_HOME/avd"
mkdir -p "$ANDROID_AVD_HOME"
echo no | avdmanager create avd --name sijil --package "$image" --device pixel \
  --path "$ANDROID_AVD_HOME/sijil.avd"
test -s "$ANDROID_AVD_HOME/sijil.avd/config.ini"
if [[ ! -s "$ANDROID_AVD_HOME/sijil.ini" ]]; then
  printf 'avd.ini.encoding=UTF-8\npath=%s/sijil.avd\ntarget=android-%s\n' "$ANDROID_AVD_HOME" "$api" > "$ANDROID_AVD_HOME/sijil.ini"
fi
emulator -list-avds | grep -Fx sijil
adb start-server
emulator -avd sijil -port 5554 -no-window -no-audio -no-boot-anim -no-snapshot \
  -gpu swiftshader_indirect -accel on > "$RUNNER_TEMP/emulator.log" 2>&1 &
emulator_pid=$!
export ANDROID_SERIAL=emulator-5554
cleanup() {
  if [[ "$?" != 0 ]]; then
    tail -30 "$RUNNER_TEMP/emulator.log"
    timeout 8 adb logcat -b crash -d | tail -60 || true
  fi
  kill "$emulator_pid" 2>/dev/null || true
}
trap cleanup EXIT
for attempt in {1..75}; do
  kill -0 "$emulator_pid" || exit 1
  if timeout 3 adb get-state 2>/dev/null | grep -qx device; then break; fi
  sleep 2
done
timeout 10 adb wait-for-device
timeout 180 bash -c 'until [[ "$(adb shell getprop sys.boot_completed | tr -d "\r")" == 1 ]]; do sleep 2; done'
adb shell input keyevent 82
adb shell getprop ro.product.cpu.abilist

for role in manager worker; do
  package="iq.sijil.$role"
  # Exercise the actual transition from the affected APK on one emulator.
  # Subsequent releases and the second emulator use fresh installs.
  if [[ "$api" == 28 ]] && grep -qx 'version: 1.4.3+10' "apps/$role/pubspec.yaml"; then
    old="$RUNNER_TEMP/previous-$role.apk"
    digest=30e5abca1edbf7017eeb9715d1d03677412d88eb97e8f7f8fc7f78c3df67bcb9
    if [[ "$role" == manager ]]; then
      digest=a1e86e830c947d65f3393ab4e69223cac80a601ddae652001c015557fa84a95f
    fi
    curl -fsSL --retry 3 "https://github.com/rad03i2/abo_huseen/releases/download/v1.4.2-build9/sijil-$role.apk" -o "$old"
    echo "$digest  $old" | sha256sum -c -
    adb install "$old"
    adb logcat -b crash -c
    timeout 25 adb shell am start -W -n "$package/.MainActivity" || true
    sleep 4
    adb logcat -b crash -d | grep -E 'UnsatisfiedLinkError|libflutter.so|libapp.so|MissingLibraryException' | head -8 || true
    adb shell am force-stop "$package"
  fi
  adb install -r "dist/sijil-$role.apk"
  title='دخول العامل'
  if [[ "$role" == manager ]]; then title='دخول المدير'; fi
  for launch in cold resume restart; do
    if [[ "$launch" == restart ]]; then adb shell am force-stop "$package"; fi
    adb shell am start -W -n "$package/.MainActivity"
    ready=false
    for attempt in {1..8}; do
      sleep 2
      adb shell pidof "$package" >/dev/null || break
      if timeout 18 adb shell uiautomator dump /sdcard/sijil.xml >/dev/null &&
         adb exec-out cat /sdcard/sijil.xml | grep -F "$title" >/dev/null; then
        ready=true
        break
      fi
    done
    if [[ "$ready" != true ]]; then
      echo "Login screen missing on Android API $api: $role $launch" >&2
      exit 1
    fi
    echo "Android API $api: $role $launch reached login"
    adb shell input keyevent 3
  done
done
