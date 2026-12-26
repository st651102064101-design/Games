#!/bin/bash
# Two iOS simulators. Boot on demand after building to reduce memory pressure. No device builds or real cameras.
set -euo pipefail
cd "$(dirname "$0")/.."
IP=${1:?Pass iPhone simulator UDID}
PAD=${2:?Pass iPad simulator UDID}
[[ "$IP" != "$PAD" ]] || exit 1
for id in "$IP" "$PAD"; do
    xcrun simctl list devices available | grep -F "($id)" >/dev/null
done
started=()
installed=()
export I="$PWD" Q=$(mktemp -d)
P="design.st651102064101.games.popback.probe$RANDOM"
out=$(mktemp -d)
echo "Evidence in $out"
cleanup() {
    for id in "${installed[@]:-}"; do
        if [[ -n "$id" ]]; then xcrun simctl uninstall "$id" "$P" 2>/dev/null || true; fi
    done
    for id in "${started[@]:-}"; do
        if [[ -n "$id" ]]; then xcrun simctl shutdown "$id" || true; fi
    done
    rm -rf "$Q"
}
trap cleanup EXIT
python3 Tests/Full3D/setup.py
(cd "$Q/Popback" && xcodebuild -quiet -scheme Popback -project Popback.xcodeproj -configuration Release \
    -sdk iphonesimulator -destination "id=$IP" -derivedDataPath "$Q/build" \
    PRODUCT_BUNDLE_IDENTIFIER="$P" CODE_SIGNING_ALLOWED=NO build)
for id in "$IP" "$PAD"; do
    if ! xcrun simctl list devices booted | grep -F "($id) (Booted)" >/dev/null; then
        xcrun simctl boot "$id"
        started+=("$id")
    fi
    xcrun simctl bootstatus "$id" >/dev/null
    xcrun simctl install "$id" "$Q/build/Build/Products/Release-iphonesimulator/Popback.app"
    installed+=("$id")
done
# Allow simulator startup services to settle before loading both 3D scenes.
if [[ -n "${started[*]:-}" ]]; then sleep 20; fi
for mode in normal stress; do
    xcrun simctl launch "$PAD" "$P" host "$mode"
    sleep 2
    xcrun simctl launch "$IP" "$P" guest "$mode"
    for id in "$IP" "$PAD"; do
        dir=$(xcrun simctl get_app_container "$id" "$P" data)/Documents
        for n in {1..120}; do
            # Each of the four shots must hit. A miss is terminal for this
            # scenario, so preserve both logs immediately instead of timing out.
            if grep -Eq '^PASS$|^FAIL |^event fire.*HitZone[.]miss' "$dir/test.txt" 2>/dev/null; then break; fi
            sleep 1
        done
        cp "$dir/test.txt" "$out/$mode-$id.log"
        xcrun simctl io "$id" screenshot "$out/$mode-$id.png"
        if ! grep -qx PASS "$dir/test.txt"; then
            for other in "$IP" "$PAD"; do
                peer=$(xcrun simctl get_app_container "$other" "$P" data)/Documents
                cp "$peer/test.txt" "$out/$mode-$other.log" || true
            done
            exit 1
        fi
        grep -qx "step 2 center=true grip=$([[ $mode == stress ]] && echo false || echo true)" "$dir/test.txt"
        grep -q 'me=mini/98/363 other=mini/98/363' "$dir/test.txt"
        [[ $(grep -c '^event fire' "$dir/test.txt") == 4 ]] || { echo "Unexpected events in $out/$mode-$id.log" >&2; exit 1; }
        [[ $(grep -c '^rendered ' "$dir/test.txt") == 6 ]] || { echo "Unexpected events in $out/$mode-$id.log" >&2; exit 1; }
        grep -qx results "$dir/test.txt"
        grep -qx rematch "$dir/test.txt"
        if [[ $mode == normal ]] && grep -qx interrupted "$dir/test.txt"; then exit 1; fi
        if [[ $mode == stress ]]; then
            [[ $(grep -cx interrupted "$dir/test.txt") == 1 ]] || { echo "Unexpected events in $out/$mode-$id.log" >&2; exit 1; }
            [[ $(grep -cx resumed "$dir/test.txt") == 1 ]] || { echo "Unexpected events in $out/$mode-$id.log" >&2; exit 1; }
            if [[ $id == "$PAD" ]]; then
                [[ $(grep -Ex 'stall|force|interrupted|resumed' "$dir/test.txt") == $'stall\nforce\ninterrupted\nresumed' ]] || { echo "Unexpected events in $out/$mode-$id.log" >&2; exit 1; }
            fi
        fi
        cp "$dir"/*.png "$out/"
        mv "$dir/test.txt" "$out/$mode-$id.log"
        echo "PASS $mode $id"
    done
    for id in "$IP" "$PAD"; do xcrun simctl terminate "$id" "$P"; done
done
