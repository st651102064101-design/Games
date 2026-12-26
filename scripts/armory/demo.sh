#!/bin/sh
# macOS with SceneKit, Python 3 + SciPy, and ffmpeg. Uses no device or camera.
set -eu
dest=$1
shift
case "$dest" in /*) ;; *) dest="$PWD/$dest" ;; esac
cd "$(dirname "$0")/../../android"
dir=$(mktemp -d)
trap 'rm -rf "$dir"' EXIT
{
    echo 'import SceneKit'
    echo 'import AppKit'
    echo 'typealias UIColor = NSColor'
    cat ../ios/Popback/Core/WeaponMotion.swift ../ios/Popback/App/FieldKit.swift ../ios/Popback/App/Sidearm.swift
    sed -n '/^enum Weapon:/,/^}/p; /^enum HitZone:/,/^}/p' ../ios/Popback/Core/Duel.swift
    sed -n '/    final class Rig {/,/    func makeCoordinator/{/    func makeCoordinator/!p;}' ../ios/Popback/App/Blaster.swift
    cat ../scripts/armory/demo.swift
} > "$dir/main.swift"
swiftc -O -swift-version 5 "$dir/main.swift" -o "$dir/reel"
"$dir/reel" "$dir" "$@"
"${PYTHON:-python3}" ../scripts/armory/mix.py "$dir"
ffmpeg -loglevel error -y -framerate 30 -i "$dir/%04d.jpg" -i "$dir/reel.wav" \
    -i "$dir/chapters.ffmeta" -map 0:v:0 -map 1:a:0 -map_metadata 2 -map_chapters 2 \
    -c:v libx264 -crf 17 -pix_fmt yuv420p -c:a aac -b:a 192k -movflags +faststart "$dest"
