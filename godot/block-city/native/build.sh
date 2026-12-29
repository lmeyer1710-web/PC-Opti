#!/usr/bin/env bash
# Builds the frame solver extension (bin/libblock_frame.*) for Linux and Windows, and checks its maths first.
# Used by the Block City and release workflows; runs the same on a developer's Linux machine.
#   native/build.sh [linux] [windows]      (both when none given)
# Needs: g++, scons, Eigen 3.4 headers (apt: libeigen3-dev), and for Windows the MinGW-w64 cross compiler
# (apt: mingw-w64). godot-cpp is fetched at the pinned commit below into $GODOT_CPP (default ~/.cache/godot-cpp).
set -euo pipefail

here="$(cd "$(dirname "$0")" && pwd)"
GODOT_CPP="${GODOT_CPP:-$HOME/.cache/godot-cpp}"
EIGEN_DIR="${EIGEN_DIR:-/usr/include/eigen3}"
# godot-cpp's 4.5 branch: an extension built against it loads on Godot 4.5 and every later 4.x, 4.8 included.
GODOT_CPP_COMMIT="27d9dd23c83871e0619fca5dc2cddfbfd69e926a"
JOBS="${JOBS:-$(nproc)}"

targets=("$@")
if [ ${#targets[@]} -eq 0 ]; then targets=(linux windows); fi

if [ ! -f "$EIGEN_DIR/Eigen/Sparse" ]; then
  echo "Eigen headers not found in $EIGEN_DIR (install libeigen3-dev or set EIGEN_DIR)" >&2
  exit 1
fi

# The solver's own checks against textbook beams, before anything is built for the game.
g++ -O2 -std=c++17 -DNDEBUG -I"$EIGEN_DIR" -I"$here/src" "$here/tests/test_core.cpp" "$here/src/frame_core.cpp" -o "$here/test_core"
"$here/test_core"
rm -f "$here/test_core"

if [ ! -f "$GODOT_CPP/SConstruct" ]; then
  rm -rf "$GODOT_CPP"
  git init -q "$GODOT_CPP"
  git -C "$GODOT_CPP" remote add origin https://github.com/godotengine/godot-cpp
fi
if [ "$(git -C "$GODOT_CPP" rev-parse HEAD 2>/dev/null || true)" != "$GODOT_CPP_COMMIT" ]; then
  git -C "$GODOT_CPP" fetch -q --depth 1 origin "$GODOT_CPP_COMMIT"
  git -C "$GODOT_CPP" checkout -q FETCH_HEAD
fi

cd "$here"
for t in "${targets[@]}"; do
  case "$t" in
    linux) scons -j"$JOBS" godot_cpp="$GODOT_CPP" eigen="$EIGEN_DIR" platform=linux target=template_release ;;
    windows) scons -j"$JOBS" godot_cpp="$GODOT_CPP" eigen="$EIGEN_DIR" platform=windows use_mingw=yes target=template_release ;;
    *) echo "unknown target $t" >&2; exit 1 ;;
  esac
done
ls -la "$here/../bin"
