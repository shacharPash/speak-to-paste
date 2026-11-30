#!/bin/bash
#
# Builds libomp from pinned LLVM source for macOS 14.0 and newer. Homebrew's
# libomp targets the macOS version of the build Mac, which would stop the app
# from launching on older macOS versions.
#
# Needs: Xcode command line tools, cmake, git.
# Usage: Scripts/build-libomp.sh
# Output: build/libomp-macos14/lib/libomp.dylib

set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
LLVM_TAG="llvmorg-23.1.6"
LLVM_COMMIT="5b10d2d74929eae78912771222c9855af97496f4"
DEPLOYMENT_TARGET="14.0"
SRC="$ROOT/build/llvm-project"
OUT="$ROOT/build/libomp-macos14"

die() { printf '\nError: %s\n' "$1" >&2; exit 1; }

if [ ! -d "$SRC/.git" ]; then
  rm -rf "$SRC"
  git clone --quiet --depth 1 --branch "$LLVM_TAG" --filter=blob:none --sparse \
    https://github.com/llvm/llvm-project.git "$SRC"
  git -C "$SRC" sparse-checkout set openmp runtimes cmake llvm/cmake llvm/utils third-party
fi
[ "$(git -C "$SRC" rev-parse HEAD)" = "$LLVM_COMMIT" ] || die "LLVM source is not at the pinned commit $LLVM_COMMIT."

if [ ! -f "$OUT/lib/libomp.dylib" ]; then
  cmake -S "$SRC/runtimes" -B "$OUT/build" \
    -DLLVM_ENABLE_RUNTIMES=openmp \
    -DCMAKE_BUILD_TYPE=Release \
    -DCMAKE_C_FLAGS="-ffile-prefix-map=$SRC/=" \
    -DCMAKE_CXX_FLAGS="-ffile-prefix-map=$SRC/=" \
    -DCMAKE_OSX_ARCHITECTURES=arm64 \
    -DCMAKE_OSX_DEPLOYMENT_TARGET="$DEPLOYMENT_TARGET" \
    -DCMAKE_INSTALL_PREFIX="$OUT" \
    -DLIBOMP_INSTALL_ALIASES=OFF \
    -DOPENMP_ENABLE_LIBOMPTARGET=OFF >/dev/null
  cmake --build "$OUT/build" --target omp -j "$(sysctl -n hw.ncpu)" >/dev/null
  cmake --install "$OUT/build" >/dev/null
fi

MINOS="$(vtool -show-build "$OUT/lib/libomp.dylib" | awk '/minos/ {print $2}')"
[ "$MINOS" = "$DEPLOYMENT_TARGET" ] || die "libomp was built for macOS $MINOS, expected $DEPLOYMENT_TARGET."
echo "$OUT/lib/libomp.dylib (macOS $MINOS and newer)"
