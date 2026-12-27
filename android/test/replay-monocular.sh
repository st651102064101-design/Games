#!/bin/bash
# Runs the APK's ARM/x86 ONNX implementation without camera access.
set -euo pipefail
: "${ANDROID_SERIAL:?Choose the emulator or test device with ANDROID_SERIAL}"
[[ $# == 1 ]] || { echo "Usage: $0 /path/to/cover-fixtures" >&2; exit 2; }
data=$(cd "$1" && pwd)
cd "$(dirname "$0")/.."
app=design.st651102064101.games.popback
apk=app/build/outputs/apk
if [[ "${SKIP_BUILD:-0}" != 1 ]]; then
    ./gradlew assembleDebug assembleDebugAndroidTest
fi
adb install -r "$apk/debug/app-debug.apk"
adb install -r "$apk/androidTest/debug/app-debug-androidTest.apk"
folder=cache/cover-replay
out=$(mktemp)
trap 'adb shell run-as "$app" rm -r "$folder"; rm "$out"' EXIT
adb shell run-as "$app" mkdir -p "$folder"
manifest=../tests/cover-fixtures/points.json
while read -r file; do
    image="$data/$file"
    if [[ "$file" == points.json ]]; then image="$manifest"; fi
    [[ "$file" =~ ^[a-zA-Z0-9._-]+$ ]] || exit 2
    adb shell -T "run-as $app tee $folder/$file >/dev/null" < "$image"
    adb shell run-as "$app" test -s "$folder/$file" </dev/null
done < <(python3 -c 'import json,sys; print("points.json",*json.load(open(sys.argv[1])),sep="\n")' "$manifest")
adb shell am instrument -w -e class "$app.MonocularTest" "$app.test/androidx.test.runner.AndroidJUnitRunner" | tee "$out"
grep -q '^OK (2 tests)' "$out"
