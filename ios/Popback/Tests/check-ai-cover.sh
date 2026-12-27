#!/bin/sh
set -eu
fixtures=$(cd "${1:?Pass the directory created by tests/cover-fixtures/download.py}" && pwd)
cd "$(dirname "$0")/.."
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT
xcrun coremlcompiler compile Resources/DepthAnythingV2SmallF16.mlpackage "$out"
swiftc -swift-version 5 -O Core/*.swift App/MonocularCover.swift App/RoomCover.swift Tests/CoverReplay.swift -o "$out/cover"
"$out/cover" "$fixtures" ../../tests/cover-fixtures/points.json "$out/DepthAnythingV2SmallF16.mlmodelc"
