#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT
# Compile the iOS Canvas directly on macOS without bundling UIKit or a camera.
{ echo 'import SwiftUI'; sed -n '/^struct CombatField {/,$p' App/Popback.swift; } > "$out/Field.swift"
# Isolate discovery from the local Wi-Fi and keep the production TLS handshake.
cp Core/*.swift "$out/"
port=$(python3 -c 'import socket;s=socket.socket();s.bind(("127.0.0.1",0));print(s.getsockname()[1])')
sed -i '' -e "s/NWListener(using: room.parameters)/NWListener(using: room.parameters,on: $port)/" \
    -e '/server.service = /d' -e "s/^        search(room)$/        attach(NWConnection(host:\"127.0.0.1\",port:$port,using:room.parameters))/" "$out/Room.swift"
swiftc -swift-version 5 "$out"/{Duel,Room,Target,TrainingRound,WeaponMotion}.swift "$out/Field.swift" Tests/PairEffects.swift -o "$out/pair"
"$out/pair"
