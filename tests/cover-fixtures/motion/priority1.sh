#!/bin/bash
# Run sequentially because installing an APK terminates any active instrumentation.
set -euo pipefail
: "${ANDROID_SERIAL:?Select an Android test emulator}"
if [[ $# != 4 ]]; then
    echo 'Usage: priority1.sh motion-directory photo-directory person.jpg desk.jpg' >&2
    exit 2
fi
root=$(cd "$(dirname "$0")/../../.." && pwd)
out=$(mktemp -d)
echo "Replay logs in $out"
bash "$root/ios/Popback/check.sh" "$3" "$4"
bash "$root/ios/Popback/Tests/check-pair.sh"
bash "$root/ios/Popback/Tests/check-ai-cover.sh" "$2"
bash "$root/ios/Popback/Tests/check-motion.sh" "$1" >"$out/apple"
bash "$root/android/test/replay-motion.sh" "$1" >"$out/android"
python3 "$root/tests/cover-fixtures/motion/score.py" "$1/labels.json" "$out/apple" "$out/android"
bash "$root/android/test/replay-monocular.sh" "$2"
bash "$root/android/test/verify-play.sh" "$3" "$4"
TEST_MINIGUN=1 bash "$root/android/test/crossplay.sh" "$3" "$4"
RECONNECTS=100 TEST_MINIGUN=0 bash "$root/android/test/crossplay.sh"
# Report all scored errors even when the functional tests succeeded.
python3 - "$1/labels.json" "$out/apple" "$out/android" <<'PY'
import json,sys
labels=json.load(open(sys.argv[1]))
failed=False
for path in sys.argv[2:]:
    frames=[list(map(int,l.split()[1:])) for l in open(path) if l.startswith('FRAME ')]
    bad=[i for i,blocked,hit,ms,available in frames if blocked!=hit or
         (labels[i][1]>=0 and (not available or blocked!=labels[i][1]))]
    print(path, 'incorrect or missing decisions',bad)
    failed |= bool(bad)
sys.exit(int(failed))
PY
