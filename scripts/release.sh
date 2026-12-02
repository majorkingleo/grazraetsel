#!/usr/bin/env bash
#
# Build the Windows release archive.
#
#   scripts/release.sh --win-only --skip-test
#
# What it does:
#   1. refuse a dirty working tree; warn if VERSION.txt has no matching tag
#   2. run scripts/build-win32.sh (regenerates version.h from VERSION.txt + HEAD)
#   3. run the Wine GUI smoke test, unless --skip-test
#   4. stage the exes, runtime DLLs, icon and the licence files, strip them
#   5. write dist/grazraetsel-<version>-win64.zip and its .sha256
#
# Linux packaging is still open (TODO): it needs a .tar.gz that preserves the
# libFOX-2.0.so symlink chain, the executable bits and Uhrturm_Graz.png.
#
# Options:
#   --win-only   Windows build (currently the only implemented target)
#   --skip-test  skip the Wine smoke test
#   -h|--help    show this help
#
# Environment:
#   CXX, STRIP   as in scripts/build-win32.sh
#
set -euo pipefail

ROOT=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
DIST="$ROOT/dist"
OUT="$ROOT/build-win32"
STRIP=${STRIP:-x86_64-w64-mingw32-strip}

win_only=no
skip_tests=no

while [ $# -gt 0 ]; do
  case "$1" in
    --win-only) win_only=yes; shift ;;
    --linux-only|--linux)
      echo "error: Linux packaging is not implemented yet (TODO)" >&2
      echo "       it needs a .tar.gz with the libFOX symlink chain and the icon" >&2
      exit 2 ;;
    --skip-test|--skip-tests) skip_tests=yes; shift ;;
    -h|--help) sed -n '2,24p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) echo "error: unknown option '$1'" >&2; exit 2 ;;
  esac
done
[ "$win_only" = yes ] || echo "==> no target given, building Windows only (Linux: TODO)"

VERSION=$("$ROOT/scripts/gen-version.sh" --print)
COMMIT=$(git -C "$ROOT" rev-parse --short HEAD 2>/dev/null || echo unknown)
NAME="grazraetsel-$VERSION-win64"
STAGE="$DIST/$NAME"
ZIP="$DIST/$NAME.zip"

echo "== GRAZWORTRÄTSEL-Ripper $VERSION ($COMMIT) ================"

# ---- preconditions ---------------------------------------------------------
dirty=$(git -C "$ROOT" status --porcelain --untracked-files=no)
if [ -n "$dirty" ]; then
  echo "error: the working tree has uncommitted changes; commit them first" >&2
  echo "$dirty" >&2
  exit 1
fi

if git -C "$ROOT" submodule status -- extern/fox-toolkit-phase2 2>/dev/null |
     grep -q '^-'; then
  echo "error: extern/fox-toolkit-phase2 is not initialized" >&2
  echo "       run: git submodule update --init extern/fox-toolkit-phase2" >&2
  exit 1
fi

if git -C "$ROOT" rev-parse -q --verify "refs/tags/v$VERSION" >/dev/null; then
  echo "==> tag v$VERSION is present"
else
  echo "warning: no tag v$VERSION; the About box will show commit $COMMIT" >&2
fi

# ---- build -----------------------------------------------------------------
echo "==> building the Win32 binaries"
if ! "$ROOT/scripts/build-win32.sh"; then
  echo "error: the Win32 build failed; dependencies missing?" >&2
  echo "       scripts/build-mupdf-mingw.sh" >&2
  echo "       extern/fox-toolkit-phase2/scripts/build-fox2-mingw-cross.sh --cmake --release" >&2
  exit 1
fi

# ---- test ------------------------------------------------------------------
if [ "$skip_tests" = no ]; then
  echo "==> Wine smoke test"
  smoke_stop() { "$ROOT/scripts/wine-gui-smoke.sh" --stop >/dev/null 2>&1 || true; }
  trap smoke_stop EXIT
  sample="$ROOT/sample_data/29. November 2026.pdf"
  if [ -f "$sample" ]; then
    "$ROOT/scripts/wine-gui-smoke.sh" "$sample"
  else
    "$ROOT/scripts/wine-gui-smoke.sh"
  fi
  smoke_stop
  trap - EXIT
else
  echo "==> tests skipped (--skip-test)"
fi

# ---- stage -----------------------------------------------------------------
echo "==> staging $STAGE"
rm -rf -- "$STAGE" "$ZIP" "$ZIP.sha256"
mkdir -p -- "$STAGE"

for f in grazraetsel.exe pdfrip.exe \
         libFOX-2.0.dll libgcc_s_seh-1.dll libstdc++-6.dll \
         libwinpthread-1.dll Uhrturm_Graz.ico; do
  [ -f "$OUT/$f" ] || { echo "error: missing $OUT/$f" >&2; exit 1; }
  cp -f "$OUT/$f" "$STAGE/"
done
for f in README.md LICENCE.txt NOTICE.md VERSION.txt; do
  cp -f "$ROOT/$f" "$STAGE/"
done

# The build script strips its own executables already; do it again on the
# staged copies so a release is stripped even when that step changes. FOX's
# CMake build keeps -g unless FOX_STRIP=ON, so the shipped DLL needs it too;
# stripping removes the debug sections and keeps the export table.
echo "==> stripping the binaries"
"$STRIP" --strip-unneeded "$STAGE"/*.exe "$STAGE/libFOX-2.0.dll"

# ---- archive ---------------------------------------------------------------
echo "==> writing $ZIP"
if command -v zip >/dev/null 2>&1; then
  (cd "$DIST" && zip -qr "$NAME.zip" "$NAME")
else
  # zip(1) is not part of every build host; Python is already used for the
  # icons and the screenshot tooling.
  python3 - "$STAGE" "$ZIP" <<'PY'
import os
import sys
import zipfile

stage, out = sys.argv[1], sys.argv[2]
root = os.path.dirname(stage)
with zipfile.ZipFile(out, "w", zipfile.ZIP_DEFLATED) as archive:
    for dirpath, dirnames, filenames in os.walk(stage):
        dirnames.sort()
        for name in sorted(filenames):
            full = os.path.join(dirpath, name)
            archive.write(full, os.path.relpath(full, root))
PY
fi
(cd "$DIST" && sha256sum "$(basename "$ZIP")" > "$(basename "$ZIP").sha256")

echo "== release ready ============================================"
ls -l "$ZIP" "$ZIP.sha256"
cat "$ZIP.sha256"
echo "version $VERSION, commit $COMMIT"
echo "Linux packaging: TODO (see the header of this script)"
echo
echo "MuPDF is AGPL-3.0: publish the corresponding source (or a written"
echo "offer) together with these binaries; FOX stays a replaceable DLL."
