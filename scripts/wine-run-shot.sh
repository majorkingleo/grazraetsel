#!/usr/bin/env bash
# Launch an arbitrary exe in the headless sway sandbox and screenshot it.
#   scripts/wine-run-shot.sh EXE [ARG...]
set -uo pipefail
ROOT=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
RUN="$ROOT/tmp/sway-wine"
export XDG_RUNTIME_DIR="$RUN" WAYLAND_DISPLAY=wayland-1
export SWAYSOCK=$(ls "$RUN"/sway-ipc.*.sock | head -1)
export WINEDEBUG=-all
export WINEDLLOVERRIDES="mscoree,mshtml="
unset DISPLAY

window_up() { swaymsg -t get_tree | grep -q 'GRAZWORTR'; }

EXE="$1"; shift || true
OUT="$RUN/shot-$(basename "$EXE" .exe).png"
LOG="$ROOT/build-logs/gui-$(basename "$EXE" .exe).log"

swaymsg '[title="GRAZWORTRÄTSEL-Ripper"] kill' >/dev/null 2>&1
sleep 1

ARGS=""
for a in "$@"; do ARGS="$ARGS '$a'"; done
swaymsg exec "'$EXE'$ARGS >'$LOG' 2>&1" >/dev/null 2>&1
for _ in $(seq 1 60); do window_up >/dev/null && break; sleep 0.5; done
sleep 10
if ! window_up >/dev/null; then
  echo "NOT RUNNING"; head -10 "$LOG"; exit 1
fi
grim "$OUT"
magick "$OUT" -format "screenshot mean=%[fx:mean] %wx%h -> $OUT\n" info:
