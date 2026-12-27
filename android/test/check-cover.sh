#!/bin/bash
# Offline regression. Requires Java 17. On macOS with Android SDK, NDK and
# Emulator installed, also compile the production shaders and inspect RGBA.
set -euo pipefail
cd "$(dirname "$0")/.."
src="$PWD/app/src/main/java/design/st651102064101/games/popback"
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT
javac -d "$out" "$src/CoverDepth.java" test/CoverCheck.java
java -ea -cp "$out" design.st651102064101.games.popback.CoverCheck

sdk=${ANDROID_HOME:-${ANDROID_SDK_ROOT:-}}
lib="$sdk/emulator/lib64/gles_angle"
if [[ ! -f "$lib/libswiftshader_libEGL.dylib" || ! -d "$sdk/ndk" ]]; then
    echo 'SKIP: Android SDK offscreen SwiftShader or NDK unavailable'
    exit 0
fi
headers=$(find "$sdk/ndk" -path '*/sysroot/usr/include/EGL/egl.h' -print -quit)
include="${headers%/EGL/egl.h}"
for name in EGL GLES2 KHR; do
    cp -R "$include/$name" "$out/"
done
python3 - "$src/ModelRenderer.java" "$out" <<'PY'
from pathlib import Path
import sys
source=Path(sys.argv[1]).read_text()
for name in ['FRAGMENT','VERTEX']:
    body=source.split('String '+name+'="""')[1].split('"""')[0]
    (Path(sys.argv[2])/name).write_text(body)
PY
clang -I"$out" test/CoverRender.c -L"$lib" -Wl,-rpath,"$lib" -lswiftshader_libEGL -lswiftshader_libGLESv2 -o "$out/cover"
(cd "$out" && ./cover)
