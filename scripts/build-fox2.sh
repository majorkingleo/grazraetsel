#!/usr/bin/env bash
#
# Build the vendored FOX 2 library for one platform, with everything this
# application does not use switched off.
#
#   scripts/build-fox2.sh                      # wayland, release
#   scripts/build-fox2.sh --platform x11
#   scripts/build-fox2.sh --clean --debug
#
# extern/fox-toolkit-phase2 is a submodule shared with the toolkit project, so
# this wrapper owns the option set instead of patching its build script. The
# result is consumed directly from the build tree by CMake - nothing is
# installed, and the submodule stays untouched.
#
# Off, because the application never creates the corresponding widget or
# loads the corresponding format:
#
#   OPENGL   GL canvases (FXGLCanvas) - drops libGL, libEGL, libwayland-egl
#   JXL/TIFF/WEBP/JP2  image codecs - drops libjxl, libtiff, libwebp, libhwy,
#            libbrotli*, libdeflate, libjbig, libzstd
#   CUPS     print dialogs
#   TESTS    the FOX test programs, which add build time and nothing else
#
# On, because the platform needs them: JPEG, ZLIB, BZ2LIB, LZMA (streams),
# FreeType and fontconfig (the Wayland backend has no server-side fonts).
#
# Options:
#   --platform NAME  wayland (default) or x11
#   --clean          delete the build directory first
#   --debug          Debug build instead of Release
#   --check          only print the resolved options and the build directory
#   -h, --help       show this help
#
# Environment:
#   FOX_BUILD_DIR  build directory
#                  (default: extern/fox-toolkit-phase2/tmp/build-fox2-<platform>)
#
set -euo pipefail

ROOT=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
FOX_REPO="$ROOT/extern/fox-toolkit-phase2"
FOX_SRC="$FOX_REPO/fox2"

platform=wayland
clean=no
check_only=no
build_type=Release

while [ $# -gt 0 ]; do
  case "$1" in
    --platform)
      [ $# -gt 1 ] || { echo "error: --platform needs a name" >&2; exit 2; }
      platform=$2; shift ;;
    --clean) clean=yes ;;
    --debug) build_type=Debug ;;
    --check) check_only=yes ;;
    -h|--help) sed -n '2,36p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) echo "error: unknown option '$1'" >&2; exit 2 ;;
  esac
  shift
done

case "$platform" in
  wayland|x11) ;;
  *) echo "error: --platform must be wayland or x11" >&2; exit 2 ;;
esac

BUILD=${FOX_BUILD_DIR:-$FOX_REPO/tmp/build-fox2-$platform}
LIB="$BUILD/lib/libFOX-2.0.so"

echo "== FOX 2 ($platform) ========================================="
echo "source : $FOX_SRC"
echo "build  : $BUILD"
echo "type   : $build_type"

if [ ! -f "$FOX_SRC/CMakeLists.txt" ]; then
  echo "error: the FOX submodule is missing:" >&2
  echo "       git submodule update --init extern/fox-toolkit-phase2" >&2
  exit 1
fi

# A build tree for another platform would silently produce the wrong library.
if [ -f "$BUILD/CMakeCache.txt" ]; then
  other=$(grep -m1 '^FOX_PLATFORM:' "$BUILD/CMakeCache.txt" || true)
  case "$other" in
    *"=$platform") ;;
    "") ;;
    *) echo "error: $BUILD was configured for a different platform:" >&2
       echo "       $other" >&2
       echo "       rerun with --clean, or set FOX_BUILD_DIR" >&2
       exit 1 ;;
  esac
fi

cmake_args=(
  -DFOX_PLATFORM="$platform"
  -DCMAKE_BUILD_TYPE="$build_type"
  -DFOX_BUILD_TESTS=OFF
  -DFOX_WITH_OPENGL=OFF
  -DFOX_WITH_JXL=OFF
  -DFOX_WITH_TIFF=OFF
  -DFOX_WITH_WEBP=OFF
  -DFOX_WITH_JP2=OFF
  -DFOX_WITH_CUPS=OFF
  -DFOX_WITH_JPEG=ON
  -DFOX_WITH_ZLIB=ON
  -DFOX_WITH_BZ2LIB=ON
  -DFOX_WITH_LZMA=ON
  -DFOX_FOXTRACE=OFF
  -DFOX_STRIP=ON
)

if [ "$check_only" = yes ]; then
  printf 'options: %s\n' "${cmake_args[*]}"
  exit 0
fi

for tool in cmake ninja; do
  command -v "$tool" >/dev/null || { echo "error: $tool not found on PATH" >&2; exit 1; }
done

if [ "$clean" = yes ]; then
  echo "==> removing $BUILD"
  rm -rf -- "$BUILD"
fi
mkdir -p -- "$BUILD"

echo "==> cmake configure"
cmake -S "$FOX_SRC" -B "$BUILD" -G Ninja "${cmake_args[@]}"

# Only the library: the applications and tests are not built, and the install
# rules are not used.
echo "==> cmake build (target FOX)"
cmake --build "$BUILD" --target FOX -j "$(nproc 2>/dev/null || echo 4)"

[ -e "$LIB" ] || { echo "error: $LIB was not produced" >&2; exit 1; }
# The linker creates the shared object 0755. A library is data, and fixing the
# mode here keeps every install path in agreement - including CMake versions
# that ignore install(DIRECTORY ... FILE_PERMISSIONS).
chmod 0644 "$BUILD"/lib/libFOX-2.0.so.*
echo "== done =="
ls -l "$BUILD/lib/"libFOX-2.0.so*
