#!/usr/bin/env bash
#
# Regenerate the desktop icons from the Uhrturm SVG.
#
# The results are committed, so a normal build needs neither this script nor
# its tools; run it only when the artwork or the size list changes.
#
#   resources/icons/Uhrturm_Graz-plain.svg   flattened artwork (see
#                                            scripts/make-appicon.sh)
#   resources/icons/Uhrturm_Graz.ico         Windows: 16 to 256 px, 32 bit
#                                            RGBA, transparent background
#   resources/icons/Uhrturm_Graz.png         Linux launcher icon, 256 px
#   resources/icons/hicolor/<size>/apps/grazraetsel.png
#                                            the freedesktop icon theme tree the
#                                            install rules copy as-is; a 256 px
#                                            PNG alone makes desktops scale
#                                            down for 16 to 48 px menu icons
#
# Sizes: the .ico holds 16, 24, 32, 48, 64, 128 and 256 pixels,
# PNG-compressed as Windows Vista and later expect. The tower is taller than
# wide, so it is centred on a square canvas with a 6 % margin instead of being
# stretched.
#
set -euo pipefail

ROOT=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
SVG="$ROOT/resources/icons/Uhrturm_Graz-plain.svg"
ICO="$ROOT/resources/icons/Uhrturm_Graz.ico"
PNG="$ROOT/resources/icons/Uhrturm_Graz.png"
HICOLOR="$ROOT/resources/icons/hicolor"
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

# 2. centre it on a transparent square canvas and write both icon files
python3 - "$TMP/tower.png" "$ICO" "$PNG" "$HICOLOR" "$CANVAS" "${SIZES[@]}" <<'PY'
import os
import sys
from PIL import Image

src, ico, png, hicolor, canvas_size, *sizes = sys.argv[1:]
canvas_size = int(canvas_size)
tower = Image.open(src).convert("RGBA")
canvas = Image.new("RGBA", (canvas_size, canvas_size), (0, 0, 0, 0))
canvas.paste(tower, ((canvas_size - tower.width) // 2,
                     (canvas_size - tower.height) // 2), tower)
canvas.save(ico, format="ICO", sizes=[(int(s), int(s)) for s in sizes])
canvas.resize((256, 256), Image.Resampling.LANCZOS).save(png, format="PNG")
print(f"{ico}: {', '.join(s + 'x' + s for s in sizes)}")
print(f"{png}: 256x256")

# The hicolor tree: one PNG per size, scaled from the 1024 px canvas rather
# than from the 256 px one, so the small sizes stay clean.
for size in sizes:
    px = int(size)
    out_dir = os.path.join(hicolor, f"{px}x{px}", "apps")
    os.makedirs(out_dir, exist_ok=True)
    canvas.resize((px, px), Image.Resampling.LANCZOS).save(
        os.path.join(out_dir, "grazraetsel.png"), format="PNG")
print(f"{hicolor}: {', '.join(s + 'x' + s for s in sizes)}")
PY

ls -l "$ICO" "$PNG"
ls -l "$HICOLOR"/*/apps/grazraetsel.png
