#!/bin/sh
# Build the video tutorial sprite sheet from the iOS model. Requires macOS, Xcode, ffmpeg and cwebp.
set -eu
cd "$(dirname "$0")/.."
./tools/export.sh
dir=$(mktemp -d)
trap 'rm -rf "$dir"' EXIT
{
    echo 'import SceneKit'
    echo 'import AppKit'
    echo 'typealias UIColor = NSColor'
    cat ../ios/Popback/Core/WeaponMotion.swift ../ios/Popback/App/FieldKit.swift ../ios/Popback/App/Sidearm.swift
    sed -n '/^enum Weapon:/,/^}/p; /^enum HitZone:/,/^}/p' ../ios/Popback/Core/Duel.swift
    sed -n '/    final class Rig {/,/    func makeCoordinator/{/    func makeCoordinator/!p;}' ../ios/Popback/App/Blaster.swift
    sed -n '/^enum DroneModel/,$p' ../ios/Popback/App/Blaster.swift
    cat tools/Atlas.swift
} > "$dir/main.swift"
swiftc -swift-version 5 "$dir/main.swift" -o "$dir/render"
"$dir/render" "$dir"
ffmpeg -loglevel error -y -i "$dir/blaster%02d.png" -vf "crop=672:336:224:112,tile=6x14" -frames:v 1 "$dir/blaster.png"
cwebp -quiet -q 94 -alpha_q 95 "$dir/blaster.png" -o ../scripts/popback-guide/blaster.webp
