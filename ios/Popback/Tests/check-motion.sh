#!/bin/sh
set -eu
fixtures=$(cd "${1:?Pass the directory created by sequence.py}" && pwd)
cd "$(dirname "$0")/.."
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT
xcrun coremlcompiler compile Resources/DepthAnythingV2SmallF16.mlpackage "$out"
swiftc -swift-version 5 -O Core/*.swift App/MonocularCover.swift Tests/MotionReplay.swift -o "$out/cover"
"$out/cover" "$fixtures" "$out/DepthAnythingV2SmallF16.mlmodelc"
