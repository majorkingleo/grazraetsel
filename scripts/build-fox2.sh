#!/usr/bin/env bash
#
# Build the vendored FOX 2 library for one platform, with everything this
# application does not use switched off.
#
#   scripts/build-fox2.sh                      # wayland, release
#   scripts/build-fox2.sh --platform x11
#   scripts/build-fox2.sh --platform win32     # cross-compiled with MinGW-w64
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
# The Windows build generates the library icon table with a *host* reswrap:
# FOX's CMake runs its own reswrap target, which under cross compilation is a
# Windows binary that cannot be executed. So a native reswrap is compiled with
# the host compiler, the icon table is generated with it, and only then is the
# library built - no Wine, no emulator, no change to the submodule.
#
# Options:
#   --platform NAME  wayland (default), x11 or win32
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
  wayland|x11|win32) ;;
  *) echo "error: --platform must be wayland, x11 or win32" >&2; exit 2 ;;
esac

BUILD=${FOX_BUILD_DIR:-$FOX_REPO/tmp/build-fox2-$platform}
case "$platform" in
  win32) LIB="$BUILD/lib/libFOX-2.0.dll.a" ;;
  *)     LIB="$BUILD/lib/libFOX-2.0.so" ;;
esac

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
if [ "$platform" = win32 ]; then
  cmake_args+=(-DCMAKE_TOOLCHAIN_FILE="$ROOT/cmake/toolchain-mingw-w64.cmake")
fi
# CMAKE_BUILD_TYPE last: the platform-specific toolchain file above must not
# be overridden by an earlier -D.
cmake_args+=(-DCMAKE_BUILD_TYPE="$build_type")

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

if [ "$platform" = win32 ]; then
  # FOX generates the library icon table by running its reswrap target, which
  # under cross compilation is a Windows binary: "$<TARGET_FILE:reswrap>" is
  # not touched by CMAKE_CROSSCOMPILING_EMULATOR, so neither a toolchain file
  # nor Wine is needed - what is needed is a reswrap that this host can run.
  #
  # reswrap.cpp is standalone, so: build the cross target (only so that the
  # dependency edge is satisfied), compile the same source with the host
  # compiler, and put that binary where the target's output is. Ninja then
  # runs the icon rule with a working tool and generates the table itself.
  echo "==> cmake build (target reswrap)"
  cmake --build "$BUILD" --target reswrap -j "$(nproc 2>/dev/null || echo 4)"

  echo "==> host reswrap"
  HOST_RESWRAP="$BUILD/host/reswrap"
  mkdir -p "$BUILD/host"
  "${CXX:-g++}" -O2 -o "$HOST_RESWRAP" "$FOX_SRC/utils/reswrap.cpp"

  # Every place the cross build put a reswrap binary.
  replaced=0
  for candidate in "$BUILD/bin/reswrap.exe" "$BUILD/utils/reswrap.exe" \
                   "$BUILD/utils/reswrap"; do
    if [ -e "$candidate" ]; then
      cp -f "$HOST_RESWRAP" "$candidate"
      replaced=$((replaced + 1))
    fi
  done
  [ "$replaced" -gt 0 ] || {
    echo "error: the cross build produced no reswrap to replace" >&2; exit 1; }

  echo "==> cmake build (target FOX)"
  cmake --build "$BUILD" --target FOX -j "$(nproc 2>/dev/null || echo 4)"
else
  # Only the library: the applications and tests are not built, and the
  # install rules are not used.
  echo "==> cmake build (target FOX)"
  cmake --build "$BUILD" --target FOX -j "$(nproc 2>/dev/null || echo 4)"
fi

[ -e "$LIB" ] || { echo "error: $LIB was not produced" >&2; exit 1; }
# The linker creates the shared object 0755. A library is data, and fixing the
# mode here keeps every install path in agreement - including CMake versions
# that ignore install(DIRECTORY ... FILE_PERMISSIONS).
[ "$platform" = win32 ] || chmod 0644 "$BUILD"/lib/libFOX-2.0.so.*
echo "== done =="
ls -l "$BUILD/lib/"libFOX-2.0.* "$BUILD/lib/"*.dll* 2>/dev/null || true
