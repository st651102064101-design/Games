#!/bin/bash
# Same Java inference, postprocessing and CoverDepth hit tests as Android.
set -euo pipefail
[[ $# == 1 ]] || { echo "Usage: $0 /path/to/cover-fixtures" >&2; exit 2; }
data=$(cd "$1" && pwd)
cd "$(dirname "$0")/.."
src="$PWD/app/src/main/java/design/st651102064101/games/popback"
model="$PWD/app/src/main/assets/cover.onnx"
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT
jar=${ORT_JAR:-"$out/onnxruntime.jar"}
if [[ ! -f "$jar" ]]; then
    curl -fLsS https://repo.maven.apache.org/maven2/com/microsoft/onnxruntime/onnxruntime/1.22.0/onnxruntime-1.22.0.jar -o "$jar"
fi
echo "41bb3b51b6a2e489cd39f538d5a1c74e4333845ab1ccad63e752b6f19ebeee45  $jar" | shasum -a 256 -c -
echo "fcf51f1b230362b28690bb9d1809bf0431f29cad20534e3f589bd7285547f20d  $model" | shasum -a 256 -c -
python3 - ../tests/cover-fixtures/points.json > "$out/points" <<'PY'
import json, sys
for filename, groups in json.load(open(sys.argv[1])).items():
    print(filename, *(f"{label} {x} {y}" for label, points in groups.items() for x, y in points))
PY
javac -cp "$jar" -d "$out" "$src"/{CoverDepth,MonocularCover}.java test/MonocularCheck.java
java -ea -cp "$out:$jar" design.st651102064101.games.popback.MonocularCheck "$model" "$data" "$out/points"
