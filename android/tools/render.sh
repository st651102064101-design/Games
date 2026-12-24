#!/bin/sh
# Rebuild the Android animation from the original SceneKit model on a Mac with Xcode and cwebp.
set -eu
cd "$(dirname "$0")/.."
dir=$(mktemp -d)
trap 'rm -rf "$dir"' EXIT
{
    echo 'import SceneKit'
    echo 'import AppKit'
    sed -n '/final class Rig {/,/func animate(reload:/p' ../ios/Popback/App/Blaster.swift |
        sed -e '/func animate(reload:/d' -e 's/UIColor/NSColor/g' -e 's/Float/CGFloat/g' -e 's/CGCGFloat/CGFloat/g'
    echo '}'
    cat tools/Atlas.swift
} > "$dir/main.swift"
swiftc -suppress-warnings "$dir/main.swift" -o "$dir/render"
"$dir/render" "$dir"
cwebp -quiet -q 92 -m 5 "$dir/atlas.png" -o app/src/main/res/drawable-nodpi/blaster.webp
mkdir -p app/src/main/res/raw
cp "$dir/display.json" app/src/main/res/raw/display.json
