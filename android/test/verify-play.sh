#!/bin/bash
# Local replay on a selected emulator or test device. No camera is required.
set -euo pipefail
: "${ANDROID_SERIAL:?Select a test device or emulator with ANDROID_SERIAL}"
[[ $# == 2 && -r "$1" && -r "$2" ]] || { echo "Usage: $0 person.jpg table.jpg" >&2; exit 2; }
root=$(cd "$(dirname "$0")/.." && pwd)
app=design.st651102064101.games.popback
out=$(mktemp -d)
cleanup() {
    if [[ -e "$out/installed" ]]; then
        adb shell run-as "$app" rm -f cache/test-{pose,table}.jpg || true
    fi
    rm -rf "$out"
}
trap cleanup EXIT
(cd "$root"; ./gradlew assembleDebug assembleDebugAndroidTest)
adb install -r "$root/app/build/outputs/apk/debug/app-debug.apk"
adb install -r "$root/app/build/outputs/apk/androidTest/debug/app-debug-androidTest.apk"
touch "$out/installed"
adb shell run-as "$app" mkdir -p cache
adb shell -T "run-as $app tee cache/test-pose.jpg >/dev/null" < "$1"
adb shell -T "run-as $app tee cache/test-table.jpg >/dev/null" < "$2"
# Exclude live-camera tests explicitly. The test runner can report OK even
# when assumptions skip those tests or local image fixtures are missing.
for name in pose table; do adb shell "run-as $app test -s cache/test-$name.jpg"; done
adb shell am instrument -w -e localRoom yes -e stressTable yes \
    -e class "$app.RefereeTest,$app.SightTest,$app.RoomLinkTest,$app.TrainingTest,$app.DodgeDrillTest,$app.HudTest" \
    -e notClass "$app.TrainingTest#duelCamera,$app.TrainingTest#liveCamera" \
    "$app.test/androidx.test.runner.AndroidJUnitRunner" | tee "$out/results"
grep -Eq '^OK \([1-9][0-9]* tests\)' "$out/results"
