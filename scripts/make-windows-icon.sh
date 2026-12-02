#!/usr/bin/env bash
#
# Regenerate resources/icons/Uhrturm_Graz.ico from the Uhrturm SVG.
#
# The .ico is committed, so a normal build needs neither this script nor its
# tools; run it only when the artwork or the size list changes. It is what
# Windows uses for a desktop or start menu shortcut.
#
#   resources/icons/Uhrturm_Graz-plain.svg   flattened artwork (see
#                                            scripts/make-appicon.sh)
#   resources/icons/Uhrturm_Graz.ico         multi-size icon, 32 bit RGBA,
#                                            transparent background
#
# Sizes: 16, 24, 32, 48, 64, 128 and 256 pixels, PNG-compressed as Windows
# Vista and later expect. The tower is taller than wide, so it is centred on a
# square canvas with a 6 % margin instead of being stretched.
#
set -euo pipefail

ROOT=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
SVG="$ROOT/resources/icons/Uhrturm_Graz-plain.svg"
OUT="$ROOT/resources/icons/Uhrturm_Graz.ico"
SIZES=(16 24 32 48 64 128 256)
HEIGHT=900        # rendered tower height inside a 1024 px square canvas
CANVAS=1024

for tool in rsvg-convert python3; do
  command -v "$tool" >/dev/null || { echo "missing $tool" >&2; exit 1; }
done
python3 -c 'import PIL' >/dev/null 2>&1 || {
  echo "missing python3 Pillow (for the .ico container)" >&2; exit 1; }
[ -f "$SVG" ] || { echo "missing $SVG" >&2; exit 1; }

TMP=$(mktemp -d)
trap 'rm -rf -- "$TMP"' EXIT

# 1. rasterise the vector at a high resolution
rsvg-convert -h "$HEIGHT" -o "$TMP/tower.png" "$SVG"

# 2. centre it on a transparent square canvas and write the multi-size icon
python3 - "$TMP/tower.png" "$OUT" "$CANVAS" "${SIZES[@]}" <<'PY'
import sys
from PIL import Image

src, out, canvas_size, *sizes = sys.argv[1:]
canvas_size = int(canvas_size)
tower = Image.open(src).convert("RGBA")
canvas = Image.new("RGBA", (canvas_size, canvas_size), (0, 0, 0, 0))
canvas.paste(tower, ((canvas_size - tower.width) // 2,
                     (canvas_size - tower.height) // 2), tower)
canvas.save(out, format="ICO", sizes=[(int(s), int(s)) for s in sizes])
print(f"{out}: {', '.join(s + 'x' + s for s in sizes)}")
PY

echo "resources/icons/Uhrturm_Graz.ico: $(du -h "$OUT" | cut -f1)"
