#!/bin/sh
#
# Build the AppImage. Runs inside packaging/container/appimage.Dockerfile with
# the repository mounted at /src; scripts/build-package.sh starts it.
#
# The payload is the normal install tree (bin/ launcher + lib/grazraetsel/
# <platform>/ with the two binaries and their FOX copies) under AppDir/usr, so
# the launcher finds the variants through the same relative path as in a
# package. AppRun is a symlink to it - the dispatcher already resolves its own
# location, so there is nothing to duplicate.
#
set -eu

cd /src

export MUPDF_SRC=${MUPDF_SRC:-/deps/mupdf-src}
export MUPDF_BUILD_DIR=${MUPDF_BUILD_DIR:-/deps/mupdf-build}
export FOX_BUILD_ROOT=${FOX_BUILD_ROOT:-/deps}

cleanup() {
  if [ -n "${HOST_UID:-}" ] && [ -n "${HOST_GID:-}" ]; then
    for dir in /src/build /src/dist; do
      [ -e "$dir" ] && chown -R "$HOST_UID:$HOST_GID" "$dir"
    done
  fi
}
trap cleanup EXIT INT TERM

echo "== dependencies (in $FOX_BUILD_ROOT) =="
scripts/fetch-mupdf.sh
scripts/build-mupdf-linux.sh
for platform in wayland x11; do
  FOX_BUILD_DIR="$FOX_BUILD_ROOT/build-fox2-$platform" \
    scripts/build-fox2.sh --platform "$platform"
done

echo "== build =="
cmake -S . -B build/appimage -G Ninja \
  -DCMAKE_BUILD_TYPE=Release \
  -DGRZ_DEPS=vendored \
  -DGRZ_PLATFORMS="wayland;x11" \
  -DGRZ_STRIP=ON \
  -DMUPDF_SRC="$MUPDF_SRC" \
  -DMUPDF_BUILD_DIR="$MUPDF_BUILD_DIR" \
  -DFOX_BUILD_ROOT="$FOX_BUILD_ROOT"
cmake --build build/appimage
BUILD_DIR=build/appimage scripts/check-deps.sh

echo "== AppDir =="
appdir=/work/AppDir
rm -rf "$appdir"
DESTDIR="$appdir" cmake --install build/appimage --prefix /usr

# AppImage conventions: the desktop file, the icon and .DirIcon at the top
# level, and AppRun as the entry point.
cp "$appdir/usr/share/applications/grazraetsel.desktop" "$appdir/"
cp "$appdir/usr/share/icons/hicolor/256x256/apps/grazraetsel.png" "$appdir/grazraetsel.png"
cp "$appdir/grazraetsel.png" "$appdir/.DirIcon"
ln -s usr/bin/grazraetsel "$appdir/AppRun"

echo "== appimagetool =="
name="GRAZWORTRÄTSEL-Ripper-$VERSION-x86_64.AppImage"
out="/src/dist/$name"
rm -f "$out"
ARCH=x86_64 /opt/appimagetool/AppRun --no-appstream "$appdir" "$out"

echo "== done =="
ls -l "$out"
# A quick smoke test: the launcher must report the missing session instead of
# crashing, which proves extraction, the rpath and the dispatch all work.
echo "== smoke =="
if "$out" --appimage-extract-and-run 2>&1 | grep -q 'no windowing session'; then
  echo "   launcher reports the missing session"
else
  echo "error: the AppImage does not run" >&2
  exit 1
fi
