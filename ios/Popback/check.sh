#!/bin/sh
set -eu
cd "$(dirname "$0")"
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT
plutil -lint Info.plist Popback.xcodeproj/project.pbxproj
swiftc -parse App/*.swift Core/*.swift
swiftc -swift-version 5 App/DroneAudio.swift Tests/DroneAudioCheck.swift -o "$out/DroneAudioCheck"
"$out/DroneAudioCheck"
for test in Rules VisionCheck NetworkCheck
do
    swiftc -swift-version 5 Core/*.swift "Tests/$test.swift" -o "$out/$test"
    if [ "$test" = VisionCheck ] && [ "$#" -gt 0 ]; then
        "$out/$test" "$@"
    else
        "$out/$test"
    fi
done
