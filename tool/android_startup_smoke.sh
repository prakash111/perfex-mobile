#!/usr/bin/env bash
set -euo pipefail

adb shell input keyevent KEYCODE_WAKEUP
adb shell wm dismiss-keyguard
mkdir -p "$RUNNER_TEMP/startup"
start() {
  adb shell am force-stop "$PACKAGE_ID"
  adb logcat -c
  local component
  component=$(adb shell cmd package resolve-activity --brief -a android.intent.action.MAIN -c android.intent.category.LAUNCHER "$PACKAGE_ID" | tail -n 1 | tr -d '\r')
  [[ "$component" == "$PACKAGE_ID/"* ]]
  adb shell am start -W -n "$component"
}
collect() {
  adb logcat -d -s flutter:I AndroidRuntime:E | grep -iE 'CRM startup|GoException|redirect loop|FATAL EXCEPTION' > "$RUNNER_TEMP/startup/$1.log" || true
  cat "$RUNNER_TEMP/startup/$1.log"
}
verify() {
  local scenario="$1" signal="$2"
  for attempt in {1..15}; do
    adb shell uiautomator dump /sdcard/crm-startup.xml >/dev/null 2>&1 || true
    adb shell cat /sdcard/crm-startup.xml > "$RUNNER_TEMP/window.xml" 2>/dev/null || true
    if grep -Fqi "$signal" "$RUNNER_TEMP/window.xml"; then break; fi
    sleep 1
  done
  collect "$scenario"
  if ! grep -Fqi "$signal" "$RUNNER_TEMP/window.xml"; then
    printf 'Expected %s after %s startup.\n' "$signal" "$scenario"
    adb shell dumpsys activity activities | grep -E 'ResumedActivity|topResumedActivity' || true
    return 1
  fi
  if [[ "$scenario" == old ]]; then
    python3 - "$RUNNER_TEMP/window.xml" <<'PY_UI'
import sys
from xml.etree import ElementTree
for node in ElementTree.parse(sys.argv[1]).iter('node'):
    for attribute in ('text', 'content-desc'):
        value = node.get(attribute, '')
        if 'redirect loop detected' in value:
            print(value)
PY_UI
  else
    grep -Fq 'CRM startup splash mounted' "$RUNNER_TEMP/startup/$scenario.log"
    if grep -Eiq 'GoException|redirect loop|FATAL EXCEPTION' "$RUNNER_TEMP/startup/$scenario.log"; then
      return 1
    fi
  fi
  printf '%s: %s appeared\n' "$scenario" "$signal"
}
if [[ -n "$PREVIOUS_RUN" ]]; then
  old_apk=$(find "$RUNNER_TEMP/old" -name app-x86_64-release.apk -print -quit)
  adb install "$old_apk"
  start
  verify old 'redirect loop detected'
fi
apk=$(find "$RUNNER_TEMP/new" -name app-x86_64-release.apk -print -quit)
adb install -r "$apk"
start
if [[ -n "$PREVIOUS_RUN" ]]; then scenario=upgrade; else scenario=first-launch; fi
verify "$scenario" 'Sign in'
adb shell pm clear "$PACKAGE_ID"
start
verify cold 'Sign in'
start
verify repeat 'Sign in'
adb shell cmd connectivity airplane-mode enable
adb shell svc wifi disable
start
verify airplane-mode 'Connect your CRM'
