#!/usr/bin/env bash
# Close-test any Win32 exe in the sandbox and report how the process ends.
#   scripts/wine-close-test.sh EXE TITLE [ARG]
set -uo pipefail
ROOT=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
RUN="$ROOT/tmp/sway-wine"
PREFIX="$ROOT/tmp/wineprefix"
LOG="$ROOT/build-logs"
APP="$1"
TITLE="${2:-GRAZWORTR}"
ARG="${3:-}"

export XDG_RUNTIME_DIR="$RUN" WAYLAND_DISPLAY=wayland-1
export SWAYSOCK=$(ls "$RUN"/sway-ipc.*.sock | head -1)
export WINEPREFIX="$PREFIX"
export WINEDEBUG="${WINEDEBUG:--all}"
export WINEDLLOVERRIDES="mscoree,mshtml="
unset DISPLAY

WINEPREFIX="$PREFIX" wineserver -k 2>/dev/null
sleep 1

rm -f "$LOG/close.log" "$RUN/close.pid"
cat >"$RUN/launch.sh" <<EOF
#!/bin/sh
export WINEPREFIX="$PREFIX"
echo \$\$ >"$RUN/close.pid"
exec wine "$APP" "$ARG" >"$LOG/close.log" 2>&1
EOF
chmod +x "$RUN/launch.sh"
timeout 10 swaymsg exec "setsid '$RUN/launch.sh'" >/dev/null 2>&1

for _ in $(seq 1 60); do
  timeout 10 swaymsg -t get_tree 2>/dev/null | grep -q "$TITLE" && break
  sleep 0.5
done
sleep 6
echo "== closing '$TITLE' =="
timeout 10 swaymsg "[title=\"$TITLE\"] kill" >/dev/null 2>&1
sleep 6

pid=$(cat "$RUN/close.pid" 2>/dev/null || echo 0)
if [ "$pid" != 0 ] && kill -0 "$pid" 2>/dev/null; then
  echo "STILL RUNNING after close request (pid $pid)"
  kill -- "-$pid" 2>/dev/null
else
  echo "process exited"
fi
WINEPREFIX="$PREFIX" wineserver -k 2>/dev/null

echo "== log =="
grep -vE 'fixme|^0[0-9a-f]{3}:|MESA|pci id' "$LOG/close.log" | tail -12
