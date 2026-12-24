#!/bin/sh
set -eu
cd "$(dirname "$0")"
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT
plutil -lint Info.plist Popback.xcodeproj/project.pbxproj
swiftc -parse App/*.swift Core/*.swift
for test in Rules VisionCheck NetworkCheck
do
    swiftc -swift-version 5 Core/*.swift "Tests/$test.swift" -o "$out/$test"
    if [ "$test" = VisionCheck ] && [ "$#" -gt 0 ]; then
        "$out/$test" "$1"
    else
        "$out/$test"
    fi
done
