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
# Every non-system DLL the binaries import has to be in the zip; the build
# script already refuses to install a directory that would not start, this is
# the second look at what was actually packaged.
work=$(mktemp -d)
unzip -q dist/grazraetsel-*-win64.zip -d "$work"
dir=$(dirname "$(find "$work" -name grazraetsel.exe | head -1)")
missing=0
for dll in $(for f in "$dir"/*.exe "$dir"/*.dll; do
                x86_64-w64-mingw32-objdump -p "$f" 2>/dev/null |
                  sed -n 's/^\s*DLL Name: //p'
              done | sort -u | grep -viE '^(api-ms-|KERNEL32|USER32|GDI32|ADVAPI32|SHELL32|OLE32|OLEAUT32|UUID|COMDLG32|COMCTL32|WSOCK32|WS2_32|MSIMG32|WINSPOOL|IMM32|MPR|NETAPI32|SHLWAPI|VERSION|CRYPT32|WINMM|SETUPAPI|BCRYPT|RPCRT4|NTDLL|KERNELBASE|POWRPROF|DWMAPI|UxTheme|d3d|DWrite|DXGI|WINHTTP|WININET|IPHLPAPI|SECUR32|USERENV|WTSAPI32|gdiplus)'); do
  [ -f "$dir/$dll" ] || { echo "   missing $dll"; missing=1; }
done
rm -rf "$work"
[ "$missing" -eq 0 ] && echo "   complete" || { echo "error: the zip would not start on Windows" >&2; exit 1; }

echo "== done =="
ls -l dist/*.zip
