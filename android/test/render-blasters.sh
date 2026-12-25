#!/bin/sh
# Keep the original entry point in sync with the 48-frame renderer used by both rigs.
set -eu
exec "$(dirname "$0")/../tools/render.sh"
