#!/bin/bash
# A temporary, signed copy. The normal build never contains the meter.
set -euo pipefail
out=${1:?Pass a new build directory}
mkdir "$out"
out=$(cd "$out" && pwd)
cd "$(dirname "$0")/.."
python3 - "$out" <<'PY'
from pathlib import Path
import shutil, sys
root = Path(sys.argv[1]) / 'probe'
shutil.copytree('.', root, ignore=shutil.ignore_patterns('build', 'xcuserdata', '.git'))
app = root/'App/Popback.swift'
source = app.read_text()
assert source.count('Root(match: match)') == 1
app.write_text(source.replace('Root(match: match)', '''Group {
                if ProcessInfo.processInfo.environment["POPBACK_AUDIO_TEST"] != nil {
                    DroneDeviceReplay(match:match)
                } else { Root(match:match) }
            }'''))
match = root/'App/Match.swift'
source = match.read_text()
source = source.replace("final class WeaponAudio {", "final class WeaponAudio: @unchecked Sendable {")

# Same-file extensions need access to the bank and serial audio queue.
for field in ('let queue:', 'let queue =', 'var bank:', 'let engine =', 'var clips ='):
    source = source.replace('private '+field,'fileprivate '+field)
match.write_text(source+'\n'+(root/'Tests/DroneDeviceReplay.swift').read_text())
PY
cd "$out/probe"
team=${DEVELOPMENT_TEAM:-$(python3 -c 'import runpy; t=runpy.run_path("Install.command")["signing_teams"](); assert len(t)==1; print(t.pop())')}
xcodebuild -quiet -scheme Popback -configuration Release -destination generic/platform=iOS \
    -derivedDataPath "$out/build" DEVELOPMENT_TEAM="$team" build
