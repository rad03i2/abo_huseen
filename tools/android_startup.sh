#!/usr/bin/env bash
# Run on an isolated, freshly created CI emulator. No logins or backend writes.
set -euo pipefail
api="${1:?provide an Android API level}"
image="system-images;android-$api;google_apis;x86_64"
export PATH="$ANDROID_HOME/emulator:$ANDROID_HOME/platform-tools:$ANDROID_HOME/cmdline-tools/latest/bin:$PATH"
sudo chgrp "$(id -gn)" /dev/kvm
sudo chmod g+rw /dev/kvm
sdkmanager --install "platform-tools" "emulator" "$image" >/dev/null
echo no | avdmanager create avd --name sijil --package "$image" --device pixel
emulator -avd sijil -port 5554 -no-window -no-audio -no-boot-anim -no-snapshot \
  -gpu swiftshader_indirect -accel on > "$RUNNER_TEMP/emulator.log" 2>&1 &
emulator_pid=$!
export ANDROID_SERIAL=emulator-5554
cleanup() {
  if [[ "$?" != 0 ]]; then
    tail -30 "$RUNNER_TEMP/emulator.log"
    adb logcat -b crash -d | tail -60 || true
  fi
  kill "$emulator_pid" 2>/dev/null || true
}
trap cleanup EXIT
timeout 150 adb wait-for-device
timeout 180 bash -c 'until [[ "$(adb shell getprop sys.boot_completed | tr -d "\r")" == 1 ]]; do sleep 2; done'
adb shell input keyevent 82
adb shell getprop ro.product.cpu.abilist

for role in manager worker; do
  package="iq.sijil.$role"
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
      if adb shell uiautomator dump /sdcard/sijil.xml >/dev/null &&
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
