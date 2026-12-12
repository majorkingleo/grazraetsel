#!/bin/sh
#
# Build the Windows zip. Runs inside packaging/container/fedora-win64.Dockerfile
# with the repository mounted at /src; scripts/build-package.sh starts it.
#
# scripts/build-win32.sh builds MuPDF and FOX for Windows (FOX through the host
# reswrap trick, no Wine) and installs the portable directory; release.sh then
# stages it and writes the zip and its checksum.
#
set -eu

cd /src

# The mount is owned by the host user while this runs as root; without this,
# git refuses to look at it ("dubious ownership") and scripts/gen-version.sh
# and release.sh quietly fall back to "unknown"/fail.
git config --global --add safe.directory /src

# Dependencies into the volume, never into the mounted tree: a CMake cache
# records absolute paths.
export MUPDF_SRC=${MUPDF_SRC:-/deps/mupdf-src}
export MUPDF_BUILD_DIR=${MUPDF_BUILD_DIR:-/deps/mupdf-build}
export FOX_BUILD_ROOT=${FOX_BUILD_ROOT:-/deps}
# The CMake build tree goes outside the mount: its cache is bound to one
# absolute source path, and the host has its own build/win32.
export BUILD_DIR=/work/win32

cleanup() {
  if [ -n "${HOST_UID:-}" ] && [ -n "${HOST_GID:-}" ]; then
    for dir in /work /src/build-win32 /src/dist; do
      [ -e "$dir" ] && chown -R "$HOST_UID:$HOST_GID" "$dir"
    done
  fi
}
trap cleanup EXIT INT TERM

echo "== build =="
scripts/build-win32.sh --deps

echo "== zip =="
scripts/release.sh --win-only --skip-test

echo "== contents =="
unzip -l dist/grazraetsel-*-win64.zip | sed -n '4,20p'

echo "== runtime DLL closure =="
# Every non-system DLL the binaries import has to be in the zip.
work=$(mktemp -d)
unzip -q dist/grazraetsel-*-win64.zip -d "$work"
dir=$(dirname "$(find "$work" -name grazraetsel.exe | head -1)")
scripts/check-win32-dlls.sh "$dir"
rm -rf "$work"

echo "== done =="
ls -l dist/*.zip
