#!/usr/bin/env bash
# Builds Glider's slim web export template (see custom.py next to this).
# Needs Emscripten (emcc) and SCons on PATH.
# Usage: tools/web_engine/build.sh <godot version, e.g. 4.7.2> <output .zip>
set -euo pipefail
version="$1"
out="$(realpath -m "$2")"
here="$(cd "$(dirname "$0")" && pwd)"
work="${WORK_DIR:-$(mktemp -d)}"
src="$work/godot-$version-stable"
if [ ! -d "$src" ]; then
  curl -fsSL "https://github.com/godotengine/godot/releases/download/$version-stable/godot-$version-stable.tar.xz" | tar xJ -C "$work"
fi
cd "$src"
scons platform=web target=template_release threads=no lto=full profile="$here/custom.py" -j"$(nproc)"
mkdir -p "$(dirname "$out")"
cp bin/godot.web.template_release.wasm32.nothreads.zip "$out"
echo "Built $out"
