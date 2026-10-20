#!/bin/bash
# Cold-boot the full system on a fresh drive and measure input-to-redraw
# latency with qemu/tools/system-latency.py. Runs INSIDE the container (see
# `make -C qemu latency-system`).
#
#   LABEL      result name: out/run/latency/<LABEL>.json  (default: timestamp)
#   REPS       launcher arrow presses                     (default 30)
#   MENU_REPS  Options open/close pairs per application   (default 10)
#   PROFILE    1 = sample guest PCs at 1 kHz and write <LABEL>-profile.txt
#   VNC_SCALE  framebuffer zoom                           (default 1)
#   TIMEOUT    per-step budget in seconds                 (default 180)
#   QEMU_GUI_REFRESH_MS / QEMU_VNC_REFRESH_MS  host refresh ticks (30 / 33 ms)
#   ROM / ROMLOG  boot another image, and the ROMBUILD log pcprof.py maps it with
set -uo pipefail

WS="${WORKSPACE_DIR:-/workspace}"
LABEL="${LABEL:-$(date +%Y%m%d-%H%M%S)}"
REPS="${REPS:-30}"
MENU_REPS="${MENU_REPS:-10}"
PROFILE="${PROFILE:-0}"
VNC_SCALE="${VNC_SCALE:-1}"
TIMEOUT="${TIMEOUT:-180}"
OUT="$WS/out/run/latency"
RUN="$OUT/$LABEL"

case "$VNC_SCALE" in 1|2|3|4) ;; *) echo "[FAIL] invalid VNC_SCALE"; exit 2 ;; esac

# shellcheck source=system-qemu.sh
source "$WS/qemu/scripts/system-qemu.sh"
trap cleanup EXIT INT TERM

rm -rf "$RUN"
mkdir -p "$RUN"
export QEMU_ARGS="${QEMU_ARGS:-} -monitor unix:$RUN/monitor.sock,server,nowait"
if [ "$PROFILE" = 1 ]; then
    export QEMU_PCSAMPLE="$RUN/pcsample.txt:1000"
fi

echo "=== [Latency] cold boot: $LABEL (scale $VNC_SCALE, profile $PROFILE) ==="
# Boot, launcher, two application launches and their menus.
start_system_qemu "$RUN" "$RUN/serial.log" "$RUN/qemu.log" "$((TIMEOUT * 4))"

rc=0
python3 "$WS/qemu/tools/system-latency.py" --serial-log "$RUN/serial.log" \
    --out "$OUT/$LABEL.json" --label "$LABEL" --monitor "$RUN/monitor.sock" \
    --scale "$VNC_SCALE" --reps "$REPS" --menu-reps "$MENU_REPS" \
    --timeout "$TIMEOUT" || rc=$?
cleanup

if [ "$PROFILE" = 1 ] && [ -s "$RUN/pcsample.txt" ]; then
    # build-rom.sh keeps a per-mode copy; older builds left only ROMBUILD.LOG.
    romlog="${ROMLOG:-$WS/out/rom/ROMBUILD-system.LOG}"
    [ -f "$romlog" ] || romlog="$WS/out/rom/ROMBUILD.LOG"
    python3 "$WS/qemu/tools/pcprof.py" --samples "$RUN/pcsample.txt" \
        --romlog "$romlog" --windows "$OUT/$LABEL.json" \
        >"$OUT/$LABEL-profile.txt" && echo "wrote $OUT/$LABEL-profile.txt"
fi
if [ "$rc" -ne 0 ]; then
    tail -40 "$RUN/qemu.log"
fi
exit "$rc"
