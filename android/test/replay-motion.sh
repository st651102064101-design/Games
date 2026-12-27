#!/bin/bash
set -euo pipefail
: "${ANDROID_SERIAL:?Choose the test device}"
dir=$(cd "$1" && pwd)
cd "$(dirname "$0")/.."
app=design.st651102064101.games.popback
apk=app/build/outputs/apk
./gradlew assembleDebug assembleDebugAndroidTest
adb install -r "$apk/debug/app-debug.apk"
adb install -r "$apk/androidTest/debug/app-debug-androidTest.apk"
folder=cache/motion-test
adb shell run-as "$app" mkdir -p "$folder"
trap 'adb shell run-as "$app" rm -r "$folder"' EXIT
python3 - "$dir" <<'PYDATA' | adb shell -T "run-as $app tar -xf - -C $folder"
import json, pathlib, sys, tarfile
root = pathlib.Path(sys.argv[1])
count = len(json.loads((root/'labels.json').read_text()))
with tarfile.open(mode='w|',fileobj=sys.stdout.buffer) as stream:
    for name in ['labels.json']+[f'{i:04d}.png' for i in range(count)]:
        stream.add(root/name,arcname=name)
PYDATA
adb shell am instrument -w -e heatSeconds "${HEAT_SECONDS:-0}" -e class "$app.MotionTest" "$app.test/androidx.test.runner.AndroidJUnitRunner"
adb shell run-as "$app" cat "$folder/result.txt"
