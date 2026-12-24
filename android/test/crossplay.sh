#!/bin/sh
# Run on macOS, with one authorized USB Android device on the same Wi-Fi.
set -eu
cd "$(dirname "$0")/.."
app=design.st651102064101.games.popback
dir=$(mktemp -d)
cleanup() {
    if [ -n "${host:-}" ]; then kill "$host" 2>/dev/null || true; fi
    adb -d shell run-as "$app" rm -f cache/test-room.png || true
    rm -rf "$dir"
}
trap cleanup EXIT
swiftc -swift-version 5 ../ios/Popback/Core/*.swift test/AppleHost.swift -o "$dir/host"
./gradlew assembleDebug assembleDebugAndroidTest
adb -d install -r app/build/outputs/apk/debug/app-debug.apk
adb -d install -r app/build/outputs/apk/androidTest/debug/app-debug-androidTest.apk
"$dir/host" "$dir/room.png" &
host=$!
while [ ! -s "$dir/room.png" ]; do kill -0 "$host"; sleep .1; done
adb -d shell run-as "$app" mkdir -p cache
adb -d shell -T "run-as $app tee cache/test-room.png >/dev/null" < "$dir/room.png"
adb -d shell am instrument -w "$app.test/androidx.test.runner.AndroidJUnitRunner" | tee "$dir/result"
grep -q '^OK (' "$dir/result"
wait "$host"
host=
