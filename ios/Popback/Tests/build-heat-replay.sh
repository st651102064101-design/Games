#!/bin/bash
# Build in an isolated copy. A regular Release build never includes the replay UI.
set -euo pipefail
: "${DEVELOPMENT_TEAM:?Set DEVELOPMENT_TEAM for signing}"
frames=$(cd "${1:?Pass the motion replay directory}" && pwd)
out=${2:?Pass a new, empty build directory}
mkdir "$out"
out=$(cd "$out" && pwd)
cd "$(dirname "$0")/.."
python3 - "$frames" "$out" <<'PY'
import json, shutil, sys
from pathlib import Path
frames, out = map(Path, sys.argv[1:])
root=out/'probe'
shutil.copytree('.',root,ignore=shutil.ignore_patterns('build','xcuserdata','.git'))
app=root/'App/Popback.swift'
source=app.read_text()
assert source.count('Root(match: match)')==1
app.write_text(source.replace('Root(match: match)','HeatReplay()')+'\n'+
               (root/'Tests/MotionReplay.swift').read_text()+'\n'+(root/'Tests/HeatReplay.swift').read_text())
manifest=frames/'labels.json'
count=len(json.loads(manifest.read_text()))
assert count>0
for file in [manifest]+[frames/f'{i:04d}.png' for i in range(count)]:
    shutil.copy(file,root/'Resources/Sidearm'/file.name)
PY
cd "$out/probe"
xcodebuild -quiet -scheme Popback -configuration Release -destination generic/platform=iOS \
    -derivedDataPath "$out/build" DEVELOPMENT_TEAM="$DEVELOPMENT_TEAM" build
