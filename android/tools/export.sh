#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
dir=$(mktemp -d)
trap 'unlink "$dir/main.swift"; unlink "$dir/export"; rmdir "$dir"' EXIT
{
    echo 'import SceneKit'
    echo 'import AppKit'
    echo 'typealias UIColor = NSColor'
    cat ../ios/Popback/Core/WeaponMotion.swift ../ios/Popback/App/FieldKit.swift ../ios/Popback/App/Sidearm.swift
    sed -n '/^enum Weapon:/,/^}/p; /^enum HitZone:/,/^}/p' ../ios/Popback/Core/Duel.swift
    sed -n '/    final class Rig {/,/    func makeCoordinator/{/    func makeCoordinator/!p;}' ../ios/Popback/App/Blaster.swift
    sed -n '/^enum DroneModel/,$p' ../ios/Popback/App/Blaster.swift
    cat tools/Mesh.swift
} > "$dir/main.swift"
swiftc -O -swift-version 5 "$dir/main.swift" -o "$dir/export"
mkdir -p app/src/main/assets
"$dir/export" "$dir"
for mesh in "$dir"/*.bin; do
    gzip -nc9 "$mesh" > "app/src/main/assets/$(basename "$mesh" .bin).mesh"
    unlink "$mesh"
done
