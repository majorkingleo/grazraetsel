#!/usr/bin/env bash
#
# Build the Win32 GUI and console driver with MinGW-w64.
#
# This is a thin wrapper around the CMake build, like scripts/build-linux.sh:
# the same CMakeLists.txt produces both, with -DGRZ_PLATFORMS=win32 and the
# MinGW toolchain file.
#
#   scripts/build-win32.sh              # build, then install into build-win32/
#   scripts/build-win32.sh --deps       # build MuPDF and FOX for Windows first
#   scripts/build-win32.sh --clean
#
# Output: build-win32/ is the portable directory the zip is made of -
# grazraetsel.exe, pdfrip.exe, the FOX and MinGW runtime DLLs, the icon and the
# licence files. It comes from "cmake --install", so the file list is the one
# the install rules define, not a copy list that can drift.
#
# Options:
#   --deps      build the missing dependencies first (MuPDF, FOX 2 win32)
#   --clean     delete the build and output directories first
#   --debug     Debug build instead of Release
#   --check     only verify the toolchain and the dependencies
#   -h, --help  show this help
#
# Environment:
#   CXX            host compiler for the reswrap helper (default: g++)
#   FOX_BUILD_ROOT directory holding the per-platform FOX build trees
#                  (default: extern/fox-toolkit-phase2/tmp)
#   MUPDF_SRC, MUPDF_BUILD_DIR  as in scripts/build-mupdf-mingw.sh
#   BUILD_DIR      CMake build tree (default: build/win32)
#   OUT_DIR        portable directory (default: build-win32)
#
set -euo pipefail

ROOT=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
# OUT is the portable directory release.sh packages, so it stays in the tree
# (no CMake cache in it). BUILD_DIR can be moved elsewhere: a container must
# not write a CMake cache into the mounted source tree, because the cache is
# bound to one absolute source path.
OUT="${OUT_DIR:-$ROOT/build-win32}"
BUILD="${BUILD_DIR:-$ROOT/build/win32}"

FOX_REPO="$ROOT/extern/fox-toolkit-phase2"
FOX_BUILD_ROOT="${FOX_BUILD_ROOT:-$FOX_REPO/tmp}"
FOX_BUILD="$FOX_BUILD_ROOT/build-fox2-win32"
MUPDF_SRC="${MUPDF_SRC:-$ROOT/extern/mupdf}"
MUPDF_BUILD_DIR="${MUPDF_BUILD_DIR:-$MUPDF_SRC/build/mingw}"

CXX_PREFIX=x86_64-w64-mingw32

build_deps=no
clean=no
check_only=no
build_type=Release

while [ $# -gt 0 ]; do
  case "$1" in
    --deps) build_deps=yes ;;
    --clean) clean=yes ;;
    --check) check_only=yes ;;
    --debug) build_type=Debug ;;
    --release) build_type=Release ;;
    -h|--help) sed -n '2,30p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) echo "error: unknown option '$1'" >&2; exit 2 ;;
  esac
  shift
done

echo "== GRAZWORTRÄTSEL / Win32 (MinGW-w64) ======================="
echo "FOX    : $FOX_BUILD"
echo "MuPDF  : $MUPDF_BUILD_DIR"
echo "build  : $BUILD"
echo "output : $OUT"

echo "==> checking the toolchain"
missing=0
for tool in cmake ninja "${CXX_PREFIX}-g++" "${CXX_PREFIX}-windres" \
            "${CXX_PREFIX}-strip"; do
  if command -v "$tool" >/dev/null 2>&1; then
    echo "    found $tool"
  else
    echo "    warning: $tool not found" >&2
    missing=1
  fi
done
[ "$missing" -eq 0 ] ||
  echo "         install mingw-w64 (Arch) or g++-mingw-w64-x86-64-posix (Debian/Ubuntu)" >&2

mupdf_ready=yes
[ -f "$MUPDF_BUILD_DIR/libmupdf.a" ] &&
  [ -f "$MUPDF_BUILD_DIR/libmupdf-third.a" ] || mupdf_ready=no
fox_ready=yes
[ -f "$FOX_BUILD/lib/libFOX-2.0.dll.a" ] || fox_ready=no

if [ "$fox_ready" = no ] || [ "$mupdf_ready" = no ]; then
  if [ "$build_deps" = yes ]; then
    echo "==> building dependencies"
    [ "$mupdf_ready" = yes ] || "$ROOT/scripts/build-mupdf-mingw.sh"
    [ "$fox_ready" = yes ] ||
      FOX_BUILD_DIR="$FOX_BUILD" "$ROOT/scripts/build-fox2.sh" --platform win32
  else
    echo "error: missing dependencies:" >&2
    [ "$mupdf_ready" = yes ] ||
      echo "         $MUPDF_BUILD_DIR/libmupdf.a (scripts/build-mupdf-mingw.sh)" >&2
    [ "$fox_ready" = yes ] ||
      echo "         $FOX_BUILD/lib/libFOX-2.0.dll.a (scripts/build-fox2.sh --platform win32)" >&2
    echo "       rerun with --deps to build them" >&2
    exit 1
  fi
fi

if [ "$check_only" = yes ]; then
  echo "==> toolchain and dependencies look good"
  exit 0
fi

if [ "$clean" = yes ]; then
  echo "==> removing $BUILD and $OUT"
  rm -rf -- "$BUILD" "$OUT"
fi

# Dependencies are consumed, not built, by the CMake run (GRZ_DEPS=vendored):
# the two build trees above are what it links against.
cmake -S "$ROOT" -B "$BUILD" -G Ninja \
  -DCMAKE_TOOLCHAIN_FILE="$ROOT/cmake/toolchain-mingw-w64.cmake" \
  -DCMAKE_BUILD_TYPE="$build_type" \
  -DGRZ_DEPS=vendored \
  -DGRZ_PLATFORMS=win32 \
  -DGRZ_STRIP=ON \
  -DFOX_BUILD_ROOT="$FOX_BUILD_ROOT" \
  -DMUPDF_SRC="$MUPDF_SRC" \
  -DMUPDF_BUILD_DIR="$MUPDF_BUILD_DIR"
cmake --build "$BUILD"

echo "== install (the portable directory) =="
rm -rf -- "$OUT"
cmake --install "$BUILD" --prefix "$OUT"

# Whatever the exes and the FOX DLL import has to sit next to them; the set
# depends on how the distribution's MinGW links and on whether FOX found zlib
# or libjpeg, so it is read from the binaries (scripts/check-win32-dlls.sh).
echo "== runtime DLL closure =="
sysroot_dirs=()
for dir in "${MINGW_SYSROOT:-}" \
           "/usr/${CXX_PREFIX}/sys-root/mingw/bin" \
           "/usr/${CXX_PREFIX}/bin"; do
  [ -n "$dir" ] && [ -d "$dir" ] && sysroot_dirs+=(--copy-from "$dir")
done
"$ROOT/scripts/check-win32-dlls.sh" "${sysroot_dirs[@]}" "$OUT"

echo "== done =="
ls -l "$OUT"
