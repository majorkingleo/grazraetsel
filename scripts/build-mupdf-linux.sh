#!/usr/bin/env bash
#
# Build MuPDF natively for Linux into static libraries.
#
# The result is what the native GUI links against:
#
#   extern/mupdf/build/linux/libmupdf.a
#   extern/mupdf/build/linux/libmupdf-third.a
#
# MuPDF bundles its third-party code (freetype, libjpeg, openjpeg, jbig2dec,
# zlib, lcms2, brotli), so the produced libraries pull in nothing from the
# host system.
#
# The MuPDF source is downloaded into extern/mupdf when it is missing.
#
# The library is built with -DTOFU_CJK_EXT -DTOFU_NOTO -DTOFU_SIL: the Base 14
# PDF fonts and DroidSansFallback stay, the per-language CJK set, the Noto
# script fonts and Charis SIL are dropped. That removes about 32 MB of fallback
# fonts per binary. Only PDFs that reference non-embedded exotic fonts are
# affected; grazer.at embeds its fonts. Changing these flags needs --clean: ar
# keeps members that are no longer in the object list.
#
# Environment:
#   MUPDF_SRC        MuPDF source tree (default: extern/mupdf)
#   MUPDF_BUILD_DIR  output directory (default: <MUPDF_SRC>/build/linux)
#   CFLAGS           -DTOFU_CJK_EXT -DTOFU_NOTO -DTOFU_SIL, see the header
#
# Options:
#   --clean   delete the output directory first
#   --jobs=N  parallel jobs (default: all cores)
#
set -euo pipefail

ROOT=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
# MUPDF_SRC / MUPDF_BUILD_DIR: the container recipes keep both outside the
# mounted source tree, so a container build cannot overwrite the host's.
SRC="${MUPDF_SRC:-$ROOT/extern/mupdf}"
OUT_ABS="${MUPDF_BUILD_DIR:-$SRC/build/linux}"
JOBS=$(nproc 2>/dev/null || echo 4)
# Environment, not a make argument: a command line CFLAGS= replaces
# the Makefile's CFLAGS += -O2 -DNDEBUG lines.
MUPDF_CFLAGS="${CFLAGS-} -DTOFU_CJK_EXT -DTOFU_NOTO -DTOFU_SIL"

while [ $# -gt 0 ]; do
  case "$1" in
    --clean) rm -rf "$OUT_ABS"; shift ;;
    --jobs=*) JOBS="${1#--jobs=}"; shift ;;
    -h|--help) sed -n '2,26p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) echo "unknown option: $1" >&2; exit 2 ;;
  esac
done

"$ROOT/scripts/fetch-mupdf.sh"
[ -f "$SRC/Makefile" ] || { echo "missing MuPDF source at $SRC" >&2; exit 1; }
command -v gcc >/dev/null || { echo "gcc not found on PATH" >&2; exit 1; }

echo "== MuPDF native build ========================================="
echo "source : $SRC"
echo "output : $OUT_ABS"
echo "jobs   : $JOBS"
echo "==============================================================="

# Same feature switches as the MinGW cross build: keep the library small and
# keep the host system's libraries out of it.
#
#   CFLAGS          -DTOFU_CJK_EXT -DTOFU_NOTO -DTOFU_SIL, see the header
#   threading=no    no pthread dependency in the library
#   mujs=no         no JavaScript engine (not needed to crop pages)
#   html=no         no HTML/EPUB/FB2/Office engines (drops harfbuzz, gumbo,
#                   cmark-gfm)
#   extract=no      no DOCX/HTML export
#   HAVE_LIBCRYPTO=no  no OpenSSL
#   HAVE_X11/GLUT=no   no display dependencies (the GUI is FOX's job)
#
CFLAGS="$MUPDF_CFLAGS" make -C "$SRC" -j"$JOBS" \
  OUT="$OUT_ABS" \
  build=release \
  threading=no \
  HAVE_PTHREAD=no \
  HAVE_X11=no \
  HAVE_GLUT=no \
  HAVE_LIBCRYPTO=no \
  mujs=no \
  html=no \
  extract=no \
  libs

for lib in libmupdf.a libmupdf-third.a; do
  [ -f "$OUT_ABS/$lib" ] || { echo "missing $OUT_ABS/$lib" >&2; exit 1; }
  printf '%s: %s objects\n' "$lib" "$(ar t "$OUT_ABS/$lib" | wc -l)"
done

echo "== MuPDF native build done ===================================="
