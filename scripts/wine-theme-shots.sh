#!/usr/bin/env bash
# Screenshot the GUI once per built-in theme preset.
#   scripts/wine-theme-shots.sh [PDF]
set -uo pipefail
ROOT=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
RUN="$ROOT/tmp/sway-wine"
PREFIX="$ROOT/tmp/wineprefix"
LOG="$ROOT/build-logs"
APP="$ROOT/build-win32/grazraetsel.exe"
PDF="${1:-}"

export XDG_RUNTIME_DIR="$RUN" WAYLAND_DISPLAY=wayland-1
export SWAYSOCK=$(ls "$RUN"/sway-ipc.*.sock | head -1)
export WINEPREFIX="$PREFIX" WINEDEBUG=-all WINEDLLOVERRIDES="mscoree,mshtml="
unset DISPLAY

for theme in breeze dark classic breeze-dark breeze-dark-layan bonafides-dark; do
  WINEPREFIX="$PREFIX" wineserver -k 2>/dev/null
  sleep 1
  rm -f "$RUN/theme.pid"
  ARG=""
  [ -n "$PDF" ] && ARG=$(winepath -w "$PDF")
  cat >"$RUN/launch-theme.sh" <<EOF
#!/bin/sh
export WINEPREFIX="$PREFIX"
echo \$\$ >"$RUN/theme.pid"
exec wine "$APP" --theme $theme "$ARG" >"$LOG/theme-$theme.log" 2>&1
EOF
  chmod +x "$RUN/launch-theme.sh"
  timeout 10 swaymsg exec "setsid '$RUN/launch-theme.sh'" >/dev/null 2>&1
  for _ in $(seq 1 60); do
    timeout 10 swaymsg -t get_tree 2>/dev/null | grep -q 'GRAZWORTR' && break
    sleep 0.5
  done
  sleep 5
  timeout 20 grim "$RUN/theme-$theme.png" 2>/dev/null &&
    echo "$theme: $(magick "$RUN/theme-$theme.png" -format '%[fx:mean]' info:) -> $RUN/theme-$theme.png"
  kill -- -"$(cat "$RUN/theme.pid" 2>/dev/null || echo 0)" 2>/dev/null
  sleep 1
done
WINEPREFIX="$PREFIX" wineserver -k 2>/dev/null
