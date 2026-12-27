#!/bin/sh
set -eu
# Resolve fixture names from the caller before changing to the asset directory.
start=$PWD
for path in "$@"; do
    shift
    case "$path" in
        /*) set -- "$@" "$path";;
        *) set -- "$@" "$start/$path";;
    esac
done
cd "$(dirname "$0")/.."
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT
{
    echo 'import SceneKit'
    echo 'import AppKit'
    echo 'typealias UIColor = NSColor'
    sed -n '/^enum DroneModel/,$p' App/Blaster.swift
} > "$out/Drone.swift"
swiftc -O -swift-version 5 Core/*.swift App/RoomCover.swift App/FieldKit.swift "$out/Drone.swift" Tests/CoverRender.swift -o "$out/CoverRender"
# The macOS FieldKit texture path is shared with android/tools/export.sh.
cd ../../android
"$out/CoverRender" "$@"
