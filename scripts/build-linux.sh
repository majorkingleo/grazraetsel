#!/usr/bin/env bash
#
# Build (and optionally install) the native Linux GUI and console driver.
#
# Both FOX platforms are built by default: FOX_PLATFORM is compile time and a
# Wayland client cannot talk to Xwayland, so the application ships one binary
# per session type behind the launcher in bin/.
#
# This is a thin wrapper around the CMake build, kept because the dependency
# checks and the --deps shortcut are still useful:
#
#   scripts/build-linux.sh --deps                # build FOX and MuPDF first
#   scripts/build-linux.sh                       # wayland and x11
#   scripts/build-linux.sh --platforms wayland   # only one of them
#   scripts/build-linux.sh --install             # ... then install to ~/.local
#   scripts/build-linux.sh --install /usr/local
#
# The equivalent CMake commands are
#
#   cmake -S . -B build/linux-cmake -G Ninja -DCMAKE_BUILD_TYPE=Release
#   cmake --build build/linux-cmake
#   cmake --install build/linux-cmake --prefix "$HOME/.local"
#
# Options:
#   --platforms LIST what to build, ';'-separated (default: wayland;x11)
#   --deps           build missing dependencies first (MuPDF, FOX 2)
#   --clean          delete the build directory first
#   --debug          -O0 -g instead of the release build
#   --check          only verify the environment and the dependencies
#   --install [DIR]  install after building, default prefix ~/.local
#   --run            start the GUI after building (needs a Wayland compositor)
#
# Environment:
#   FOX_BUILD_ROOT   directory holding the per-platform FOX 2 build trees
#                    (default: extern/fox-toolkit-phase2/tmp)
#   MUPDF_BUILD_DIR  MuPDF native build directory
#                    (default: extern/mupdf/build/linux)
#   CXX              as in the CMake build
#
set -euo pipefail

ROOT=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
OUT="$ROOT/build/linux-cmake"

FOX_REPO="$ROOT/extern/fox-toolkit-phase2"
FOX_BUILD_ROOT="${FOX_BUILD_ROOT:-$FOX_REPO/tmp}"
MUPDF_SRC="$ROOT/extern/mupdf"
MUPDF_BUILD="${MUPDF_BUILD_DIR:-$MUPDF_SRC/build/linux}"

platforms="wayland;x11"
build_deps=no
clean=no
check_only=no
do_run=no
install_prefix=
build_type=Release

while [ $# -gt 0 ]; do
  case "$1" in
    --platforms)
      [ $# -gt 1 ] || { echo "error: --platforms needs a list" >&2; exit 2; }
      platforms=$2; shift ;;
    --deps) build_deps=yes ;;
    --clean) clean=yes ;;
    --check) check_only=yes ;;
    --run) do_run=yes ;;
    --debug) build_type=Debug ;;
    --release) build_type=Release ;;
    --install)
      # The prefix is optional: --install DIR or a bare --install.
      if [ $# -gt 1 ] && [ "${2#-}" = "$2" ]; then
        install_prefix=$2
        shift
      else
        install_prefix="$HOME/.local"
      fi ;;
    -h|--help) sed -n '2,32p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) echo "error: unknown option '$1'" >&2; exit 2 ;;
  esac
  shift
done

if [ -n "${MSYSTEM-}" ]; then
  echo "error: this builds the native Linux binary; in MSYS2 use scripts/build-win32.sh" >&2
  exit 1
fi
for tool in cmake ninja; do
  command -v "$tool" >/dev/null || { echo "error: $tool not found on PATH" >&2; exit 1; }
done

echo "== GRAZWORTRÄTSEL / Linux + Wayland =========================="
echo "FOX    : $FOX_BUILD_ROOT/build-fox2-<platform>"
echo "MuPDF  : $MUPDF_BUILD"
echo "build  : $OUT ($platforms)"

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

missing_fox=()
for platform in $(printf '%s' "$platforms" | tr ';' ' '); do
  fox_build="$FOX_BUILD_ROOT/build-fox2-$platform"
  if [ ! -f "$fox_build/lib/libFOX-2.0.so" ]; then
    missing_fox+=("$platform")
    continue
  fi
  if ! grep -q "^FOX_PLATFORM:.*=$platform" "$fox_build/CMakeCache.txt" 2>/dev/null; then
    echo "error: $fox_build is not a $platform build (see FOX_PLATFORM in CMakeCache.txt)" >&2
    echo "       build it with: scripts/build-fox2.sh --platform $platform --clean" >&2
    exit 1
  fi
  # A FOX tree built with the optional codecs pulls libjxl, libtiff and friends
  # back in; check-deps.sh would fail at the end of the build, so say it here.
  if grep -qE '^FOX_(WITH_(JXL|TIFF|WEBP|JP2|CUPS|OPENGL)|BUILD_TESTS):BOOL=ON' \
       "$fox_build/CMakeCache.txt" 2>/dev/null; then
    echo "warning: $fox_build was built with options this application does not use" >&2
    echo "         rebuild it: scripts/build-fox2.sh --platform $platform" >&2
  fi
done
fox_ready=yes
[ ${#missing_fox[@]} -eq 0 ] || fox_ready=no
mupdf_ready=yes
[ -f "$MUPDF_BUILD/libmupdf.a" ] && [ -f "$MUPDF_BUILD/libmupdf-third.a" ] || mupdf_ready=no

if [ "$fox_ready" = no ] || [ "$mupdf_ready" = no ]; then
  if [ "$build_deps" = yes ]; then
    echo "==> building dependencies"
    [ "$mupdf_ready" = yes ] || "$ROOT/scripts/build-mupdf-linux.sh"
    # Our own wrapper, not the submodule's build script: it carries the
    # option set that keeps the dependency list narrow (see build-fox2.sh).
    for platform in "${missing_fox[@]}"; do
      "$ROOT/scripts/build-fox2.sh" --platform "$platform"
    done
  else
    echo "error: missing dependencies:" >&2
    [ "$mupdf_ready" = yes ] || echo "         $MUPDF_BUILD/libmupdf.a (scripts/build-mupdf-linux.sh)" >&2
    for platform in "${missing_fox[@]}"; do
      echo "         $FOX_BUILD_ROOT/build-fox2-$platform/lib/libFOX-2.0.so (scripts/build-fox2.sh --platform $platform)" >&2
    done
    echo "       rerun with --deps to build them, or see README.md" >&2
    exit 1
  fi
fi

if [ "$check_only" = yes ]; then
  echo "==> dependencies and environment look good"
  exit 0
fi

if [ "$clean" = yes ]; then
  echo "==> removing $OUT"
  rm -rf -- "$OUT"
fi

# The application build itself: the two dependency scripts above stay
# authoritative, CMake consumes their output (GRZ_DEPS=vendored).
cmake -S "$ROOT" -B "$OUT" -G Ninja \
  -DCMAKE_BUILD_TYPE="$build_type" \
  -DGRZ_DEPS=vendored \
  -DGRZ_PLATFORMS="$platforms" \
  -DFOX_BUILD_ROOT="$FOX_BUILD_ROOT" \
  -DMUPDF_SRC="$MUPDF_SRC" \
  -DMUPDF_BUILD_DIR="$MUPDF_BUILD"
cmake --build "$OUT"

# The dependency list is the portability contract; a library that appeared
# here only runs on the distribution that built it (scripts/check-deps.sh).
echo "== checking the dependency set =="
BUILD_DIR="$OUT" "$ROOT/scripts/check-deps.sh"

echo "== done =="
ls -l "$OUT/pdfrip" "$OUT"/*/grazraetsel

if [ -n "$install_prefix" ]; then
  echo "== installing into $install_prefix =="
  cmake --install "$OUT" --prefix "$install_prefix"
  echo "   run:      $install_prefix/bin/grazraetsel"
  echo "   menu:     $install_prefix/share/applications/grazraetsel.desktop"
  echo "             (update-desktop-database $install_prefix/share/applications)"
  echo "   remove:   rm -rf $install_prefix/bin/grazraetsel* $install_prefix/lib/grazraetsel"
  echo "             $install_prefix/share/applications/grazraetsel.desktop"
  echo "             $install_prefix/share/icons/hicolor/256x256/apps/grazraetsel.png"
  echo "             $install_prefix/share/doc/grazraetsel"
fi

if [ "$do_run" = yes ]; then
  echo "== starting the GUI =="
  exec "$OUT/grazraetsel"
fi
