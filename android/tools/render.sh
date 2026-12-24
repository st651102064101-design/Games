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
    sed -n '/^enum DroneModel/,$p' ../ios/Popback/App/Blaster.swift |
        sed -e 's/UIColor/NSColor/g' -e 's/Float/CGFloat/g' -e 's/CGCGFloat/CGFloat/g'
    cat tools/Atlas.swift
} > "$dir/main.swift"
swiftc -suppress-warnings "$dir/main.swift" -o "$dir/render"
"$dir/render" "$dir"
cwebp -quiet -q 92 -m 5 "$dir/atlas.png" -o app/src/main/res/drawable-nodpi/blaster.webp
cwebp -quiet -q 95 -m 5 "$dir/drone.png" -o app/src/main/res/drawable-nodpi/drone.webp
