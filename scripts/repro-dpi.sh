#!/usr/bin/env bash
# Run the GUI under Wine at a forced DPI (argument, e.g. 144) and capture.
set -uo pipefail
ROOT=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
RUN="$ROOT/tmp/sway-wine"
DPI="${1:-96}"
OUT="$RUN/shot-dpi$DPI.png"
export XDG_RUNTIME_DIR="$RUN" WAYLAND_DISPLAY=wayland-1
export SWAYSOCK=$(ls "$RUN"/sway-ipc.*.sock | head -1)
export WINEPREFIX="$ROOT/tmp/wineprefix"
export WINEDEBUG=-all
export WINEDLLOVERRIDES="mscoree,mshtml"
unset DISPLAY

pkill -f "wine.*grazraetsel" 2>/dev/null
sleep 1

wine reg add 'HKCU\Control Panel\Desktop' /v LogPixels /t REG_DWORD /d "$DPI" /f >/dev/null 2>&1

swaymsg exec "wine '$ROOT/build-win32/grazraetsel.exe' >'$ROOT/build-logs/gui-dpi.log' 2>&1" >/dev/null 2>&1
for _ in $(seq 1 40); do pgrep -f "wine.*grazraetsel" >/dev/null && break; sleep 0.5; done
sleep 10
grim "$OUT"
magick "$OUT" -format "dpi=$DPI mean=%[fx:mean] size=%wx%h\n" info:
