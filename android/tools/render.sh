#!/bin/sh
# Build the Android animation from the iOS model. Requires macOS, Xcode, ffmpeg and cwebp.
set -eu
cd "$(dirname "$0")/.."
dir=$(mktemp -d)
trap 'rm -rf "$dir"' EXIT
{
    echo 'import SceneKit'
    echo 'import AppKit'
    echo 'typealias UIColor = NSColor'
    sed -n '/    final class Rig {/,/    func makeCoordinator/{/    func makeCoordinator/!p;}' ../ios/Popback/App/Blaster.swift
    sed -n '/^enum DroneModel/,$p' ../ios/Popback/App/Blaster.swift
    cat tools/Atlas.swift
} > "$dir/main.swift"
swiftc -swift-version 5 "$dir/main.swift" -o "$dir/render"
"$dir/render" "$dir"
dest=app/src/main/res/drawable-nodpi
for name in blaster carbine; do
    ffmpeg -loglevel error -y -i "$dir/$name%02d.png" -vf "crop=672:336:224:112,tile=6x8" -frames:v 1 "$dir/$name.png"
    cwebp -quiet -q 94 -alpha_q 95 "$dir/$name.png" -o "$dest/$name.webp"
done
cwebp -quiet -q 95 -m 5 "$dir/drone.png" -o "$dest/drone.webp"
