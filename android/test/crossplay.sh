#!/bin/sh
# macOS + a paired USB Android on the same Wi-Fi, or ANDROID_SERIAL=emulator-....
# TEST_MINIGUN=1 exercises M134 selection, hits and ammo on both peers.
# Optional arguments are local test photos of a centered person and an empty desk.
set -eu
case $# in
    0) ;;
    2) for f in "$@"; do test -r "$f" || { echo "Cannot read $f" >&2; exit 1; }; done ;;
    *) echo 'Usage: crossplay.sh [test-person.jpg test-table.jpg]' >&2; exit 2 ;;
esac
dir=$(mktemp -d)
app=design.st651102064101.games.popback
root=$(cd "$(dirname "$0")/.." && pwd)
device() {
    if [ -n "$ANDROID_SERIAL" ]; then adb -s "$ANDROID_SERIAL" "$@"; else adb -d "$@"; fi
}
cleanup() {
    if [ -n "$host" ]; then kill "$host" 2>/dev/null || true; fi
    device shell run-as "$app" rm -f cache/test-room.png || true
    if [ "$photos" = yes ]; then device shell run-as "$app" rm -f cache/test-pose.jpg cache/test-table.jpg || true; fi
    rm -rf "$dir"
}
host=
photos=no
ANDROID_SERIAL=${ANDROID_SERIAL:-}
trap cleanup EXIT
swiftc -swift-version 5 "$root"/../ios/Popback/Core/*.swift "$root/test/AppleHost.swift" -o "$dir/host"
(cd "$root"; ./gradlew assembleDebug assembleDebugAndroidTest)
device install -r "$root/app/build/outputs/apk/debug/app-debug.apk"
device install -r "$root/app/build/outputs/apk/androidTest/debug/app-debug-androidTest.apk"
device shell run-as "$app" mkdir -p cache
if [ "$#" -eq 2 ]; then
    photos=yes
    device shell -T "run-as $app tee cache/test-pose.jpg >/dev/null" < "$1"
    device shell -T "run-as $app tee cache/test-table.jpg >/dev/null" < "$2"
fi
"$dir/host" "$dir/room.png" "$@" &
host=$!
set -- -e reconnects "${RECONNECTS:-1}" -e class "$app.CrossplayTest" -e photoExchange "$photos" -e minigun "${TEST_MINIGUN:-0}"
while [ ! -s "$dir/room.png" ]; do kill -0 "$host"; sleep .1; done
case "$ANDROID_SERIAL" in
    emulator-*)
        # The emulator cannot browse the host's Bonjour service. Still use
        # the actual game QR, encrypted listener, room traffic and reconnect.
        port=
        while [ -z "$port" ]; do
            kill -0 "$host"
            port=$(lsof -anP -iTCP -sTCP:LISTEN -p "$host" | awk 'NR>1{sub(/^.*:/,"",$9);print $9;exit}')
            sleep .1
        done
        set -- "$@" -e emulatorPort "$port" ;;
esac
device shell -T "run-as $app tee cache/test-room.png >/dev/null" < "$dir/room.png"
device shell am instrument -w "$@" "$app.test/androidx.test.runner.AndroidJUnitRunner" | tee "$dir/result"
grep -q '^OK (1 test)' "$dir/result"
wait "$host"
host=
