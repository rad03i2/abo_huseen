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
  # Check an in-place update from the signed production APK on Android 9.
  # Subsequent releases and the second emulator use fresh installs.
  if [[ "$api" == 28 ]] && grep -qx 'version: 1.4.4+11' "apps/$role/pubspec.yaml"; then
    old="$RUNNER_TEMP/previous-$role.apk"
    digest=8e203136b817c350eb560eb5f0f87dfac484304e90dc02cb4e82dbca929c4db8
    if [[ "$role" == manager ]]; then
      digest=36bdd2c52431a9449aa407beddc3d67129d4152eefbea6ec21e99b9c8902fa7c
    fi
    curl -fsSL --retry 3 "https://github.com/rad03i2/abo_huseen/releases/download/v1.4.3-build10/sijil-$role.apk" -o "$old"
    echo "$digest  $old" | sha256sum -c -
    adb install "$old"
    adb shell am start -W -n "$package/.MainActivity"
    sleep 4
    adb shell pidof "$package"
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
      adb shell dumpsys window | grep mCurrentFocus || true
      echo "Login screen missing on Android API $api: $role $launch" >&2
      exit 1
    fi
    echo "Android API $api: $role $launch reached login"
    if [[ "$launch" == cold ]]; then
      # HOME is asynchronous. Starting immediately can target the still-active
      # app and then strand the test on the launcher during the transition.
      adb shell am start -W -a android.intent.action.MAIN -c android.intent.category.HOME
      background=false
      for attempt in {1..10}; do
        sleep 1
        focus="$(adb shell dumpsys window | grep 'mCurrentFocus=' || true)"
        if [[ "$focus" == *Window* && "$focus" == */* && "$focus" != *"$package"* ]]; then
          background=true
          break
        fi
      done
      if [[ "$background" != true ]]; then
        echo "App did not leave foreground: $role" >&2
        exit 1
      fi
      adb shell pidof "$package" >/dev/null
    fi
  done
done
