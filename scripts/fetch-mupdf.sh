#!/usr/bin/env bash
#
# Download and unpack the MuPDF source into extern/mupdf when it is missing.
#
# Called by scripts/build-mupdf-linux.sh and scripts/build-mupdf-mingw.sh, so
# a fresh clone needs only a compiler: the "curl + tar" step from the README is
# gone. The tree stays untracked (see .gitignore) and is reused for both
# targets.
#
# The official release tarball is used, not the GitHub tag archive: the latter
# has empty thirdparty/ submodules, and MuPDF needs those (freetype, zlib,
# openjpeg, ...).
#
# Options:
#   --force   replace an existing extern/mupdf tree
#
# Environment:
#   MUPDF_VERSION   release to download (default: 1.28.6)
#   MUPDF_URL       complete tarball URL, overrides MUPDF_VERSION
#
set -euo pipefail

ROOT=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
# MUPDF_SRC lets a container keep the source outside the mounted tree.
DEST="${MUPDF_SRC:-$ROOT/extern/mupdf}"
VERSION="${MUPDF_VERSION:-1.28.6}"
URL="${MUPDF_URL:-https://mupdf.com/downloads/archive/mupdf-${VERSION}-source.tar.gz}"

force=no
while [ $# -gt 0 ]; do
  case "$1" in
    --force) force=yes; shift ;;
    -h|--help) sed -n '2,20p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) echo "error: unknown option '$1'" >&2; exit 2 ;;
  esac
done

# A usable tree has the Makefile and the bundled third-party sources.
if [ -f "$DEST/Makefile" ] && [ -d "$DEST/thirdparty" ] && [ "$force" = no ]; then
  echo "==> MuPDF source already in $DEST"
  exit 0
fi

if [ -e "$DEST" ] && [ "$force" = no ]; then
  echo "error: $DEST exists but is not a complete MuPDF source tree" >&2
  echo "       remove it, or run this script with --force" >&2
  exit 1
fi

if command -v curl >/dev/null 2>&1; then
  download() { curl -fSL --retry 3 -o "$2" "$1"; }
elif command -v wget >/dev/null 2>&1; then
  download() { wget -O "$2" "$1"; }
else
  echo "error: neither curl nor wget is installed" >&2
  exit 1
fi

mkdir -p "$(dirname -- "$DEST")"
TMP=$(mktemp -d "$(dirname -- "$DEST")/.mupdf-fetch.XXXXXX")
trap 'rm -rf -- "$TMP"' EXIT

ARCHIVE="$TMP/mupdf.tar.gz"
if [ -n "${MUPDF_URL-}" ]; then
  echo "==> downloading MuPDF from MUPDF_URL"
else
  echo "==> downloading MuPDF $VERSION"
fi
echo "    $URL"
download "$URL" "$ARCHIVE"

# Fail early on a truncated file or an HTML error page.
tar tzf "$ARCHIVE" >/dev/null 2>&1 || {
  echo "error: $URL did not produce a tar archive" >&2
  exit 1; }

mkdir -p "$TMP/src"
tar xzf "$ARCHIVE" --strip-components=1 -C "$TMP/src"
[ -f "$TMP/src/Makefile" ] || { echo "error: no Makefile in $URL" >&2; exit 1; }
[ -d "$TMP/src/thirdparty" ] || {
  echo "error: $URL has no thirdparty/ (use the official -source tarball)" >&2
  exit 1; }

# Replace the destination only after a complete extraction.
rm -rf -- "$DEST"
mv "$TMP/src" "$DEST"

echo "==> MuPDF source ready in $DEST"
echo "    $(wc -l <"$DEST/Makefile") lines of Makefile, thirdparty/ present"
