#!/bin/sh
# Export the live meshes and tutorial sheet from SceneKit.
set -eu
exec "$(dirname "$0")/../tools/render.sh"
