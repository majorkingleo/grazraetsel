#!/usr/bin/env bash
#
# Build the native Linux GUI and console driver against FOX 2's Wayland
# platform.
#
# Dependencies (built once, in place):
#
#   scripts/build-mupdf-linux.sh
#   extern/fox-toolkit-phase2/scripts/build-fox2-wayland.sh
#
# Use --deps to let this script run both of them when their output is missing.
#
# Output: build-native/grazraetsel, build-native/pdfrip and the FOX shared
# library next to them (the application binaries carry $ORIGIN in their
# rpath, so the directory is relocatable).
#
# Options:
#   --deps         build missing dependencies first (MuPDF, FOX 2 Wayland)
#   --clean        delete the output directory first
#   --debug        -O0 -g instead of -O2
#   --check        only verify the environment and the dependencies
#   --run          start the GUI after building (needs a Wayland compositor)
#
# Environment:
#   FOX_BUILD_DIR  FOX 2 Wayland build directory
#                  (default: extern/fox-toolkit-phase2/tmp/build-fox2-wayland)
#   MUPDF_BUILD_DIR MuPDF native build directory
#                  (default: extern/mupdf/build/linux)
#
set -euo pipefail

ROOT=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
OUT="$ROOT/build-native"

FOX_REPO="$ROOT/extern/fox-toolkit-phase2"
FOX_BUILD="${FOX_BUILD_DIR:-$FOX_REPO/tmp/build-fox2-wayland}"
FOX_INC="$FOX_REPO/fox2/include"
FOX_GEN_INC="$FOX_BUILD/include"
FOX_LIBDIR="$FOX_BUILD/lib"

MUPDF_SRC="$ROOT/extern/mupdf"
MUPDF_BUILD="${MUPDF_BUILD_DIR:-$MUPDF_SRC/build/linux}"
MUPDF_INC="$MUPDF_SRC/include"
MUPDF_LIB="$MUPDF_BUILD/libmupdf.a"
MUPDF_THIRD="$MUPDF_BUILD/libmupdf-third.a"

CXX=${CXX:-g++}

build_deps=no
clean=no
check_only=no
do_run=no
build_type=release

while [ $# -gt 0 ]; do
  case "$1" in
    --deps) build_deps=yes ;;
    --clean) clean=yes ;;
    --check) check_only=yes ;;
    --run) do_run=yes ;;
    --debug) build_type=debug ;;
    --release) build_type=release ;;
    -h|--help) sed -n '2,29p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) echo "error: unknown option '$1'" >&2; exit 2 ;;
  esac
  shift
done

if [ -n "${MSYSTEM-}" ]; then
  echo "error: this builds the native Linux binary; in MSYS2 use scripts/build-win32.sh" >&2
  exit 1
fi
command -v "$CXX" >/dev/null || { echo "error: $CXX not found on PATH" >&2; exit 1; }

echo "== GRAZWORTRÄTSEL / Linux + Wayland =========================="
echo "FOX    : $FOX_BUILD"
echo "MuPDF  : $MUPDF_BUILD"
echo "output : $OUT"
echo "==> checking Wayland client libraries"
missing=0
for pc in wayland-client xkbcommon; do
  if pkg-config --exists "$pc" 2>/dev/null; then
    echo "    found $pc $(pkg-config --modversion "$pc")"
  else
    echo "    warning: pkg-config module '$pc' not found" >&2
    missing=1
  fi
done
[ "$missing" -eq 0 ] || echo "         install libwayland-dev libxkbcommon-dev (Debian/Ubuntu) or wayland libxkbcommon (Arch)" >&2

# The FOX build must be the Wayland one; an X11 build would link and even run
# under Xwayland, but silently misses the platform this script is for.
fox_ready=yes
if [ ! -f "$FOX_LIBDIR/libFOX-2.0.so" ] && ! ls "$FOX_LIBDIR"/libFOX-2.0.so.* >/dev/null 2>&1; then
  fox_ready=no
elif ! grep -q '^FOX_PLATFORM:.*=wayland' "$FOX_BUILD/CMakeCache.txt" 2>/dev/null; then
  echo "error: $FOX_BUILD is not a Wayland build (see FOX_PLATFORM in CMakeCache.txt)" >&2
  echo "       build it with: $FOX_REPO/scripts/build-fox2-wayland.sh --clean" >&2
  exit 1
fi
mupdf_ready=yes
[ -f "$MUPDF_LIB" ] && [ -f "$MUPDF_THIRD" ] || mupdf_ready=no

if [ "$fox_ready" = no ] || [ "$mupdf_ready" = no ]; then
  if [ "$build_deps" = yes ]; then
    echo "==> building dependencies"
    [ "$mupdf_ready" = yes ] || "$ROOT/scripts/build-mupdf-linux.sh"
    [ "$fox_ready" = yes ] || "$FOX_REPO/scripts/build-fox2-wayland.sh" --release
  else
    echo "error: missing dependencies:" >&2
    [ "$mupdf_ready" = yes ] || echo "         $MUPDF_LIB (scripts/build-mupdf-linux.sh)" >&2
    [ "$fox_ready" = yes ] || echo "         $FOX_LIBDIR/libFOX-2.0.so ($FOX_REPO/scripts/build-fox2-wayland.sh)" >&2
    echo "       rerun with --deps to build them, or see README.md" >&2
    exit 1
  fi
fi

# Platform libraries of the Wayland backend, straight from the generated
# fox-config (its -L points at the install prefix, which is not used here).
# The file is not marked executable by the FOX build, hence sh.
fox_config="$FOX_BUILD/fox-config"
[ -f "$fox_config" ] || { echo "error: missing $fox_config" >&2; exit 1; }
FOX_PLATFORM_LIBS=()
for flag in $(sh "$fox_config" --libs); do
  case "$flag" in
    -L*) ;;                                  # replaced by -L$FOX_LIBDIR
    -lFOX-*) ;;                              # linked explicitly below
    *) FOX_PLATFORM_LIBS+=("$flag") ;;
  esac
done

if [ "$check_only" = yes ]; then
  echo "==> dependencies and environment look good"
  exit 0
fi

if [ "$clean" = yes ]; then
  echo "==> removing $OUT"
  rm -rf -- "$OUT"
fi
mkdir -p "$OUT"
"$ROOT/scripts/gen-version.sh" "$OUT/version.h"

if [ "$build_type" = debug ]; then
  OPTFLAGS=(-O0 -g)
else
  OPTFLAGS=(-O2)
fi

CXXFLAGS=(-std=c++17 "${OPTFLAGS[@]}" -Wall -Wextra
          -I "$ROOT/src" -I "$OUT" -I "$FOX_INC" -I "$FOX_GEN_INC"
          -I "$MUPDF_INC")
LDFLAGS_COMMON=(-Wl,--gc-sections)
MUPDF_LIBS=("$MUPDF_LIB" "$MUPDF_THIRD" -lm)

echo "== console driver =="
"$CXX" "${CXXFLAGS[@]}" "${LDFLAGS_COMMON[@]}" -o "$OUT/pdfrip" \
  "$ROOT/src/pdfengine.cpp" "$ROOT/src/pdfrip.cpp" "$ROOT/src/diag.cpp" \
  "$ROOT/src/paths.cpp" \
  "${MUPDF_LIBS[@]}"

# $ORIGIN in the rpath: the FOX library is copied next to the executables, so
# the whole directory can be moved or copied to another machine with the same
# Wayland stack. -Wl,-rpath must keep the dollar sign for the runtime linker.
echo "== GUI =="
"$CXX" "${CXXFLAGS[@]}" "${LDFLAGS_COMMON[@]}" -o "$OUT/grazraetsel" \
  "$ROOT/src/main.cpp" "$ROOT/src/mainwindow.cpp" "$ROOT/src/pdfengine.cpp" \
  "$ROOT/src/diag.cpp" "$ROOT/src/paths.cpp" \
  "$ROOT/src/appicon.cpp" "$ROOT/src/desktopicon.cpp" \
  -L "$FOX_LIBDIR" -lFOX-2.0 \
  "${MUPDF_LIBS[@]}" "${FOX_PLATFORM_LIBS[@]}" \
  -Wl,-rpath,'$ORIGIN'

echo "== runtime files =="
# The launcher written by "Create Desktop Icon" points at this icon; keep it
# next to the executable so the zipped build directory stays self-contained.
cp -f "$ROOT/resources/icons/Uhrturm_Graz.png" "$OUT/"
cp -a "$FOX_LIBDIR"/libFOX-2.0.so* "$OUT/"

echo "== done =="
ls -l "$OUT"

if [ "$do_run" = yes ]; then
  echo "== starting the GUI =="
  exec "$OUT/grazraetsel"
fi
