#!/bin/bash
# Boot the framebuffer-console ROM and validate its VNC display and input path.
# Runs INSIDE the build container (`make -C qemu test-gui`).
set -uo pipefail

WS="${WORKSPACE_DIR:-/workspace}"
TIMEOUT="${TIMEOUT:-20}"
VNC_SCALE="${VNC_SCALE:-2}"
RUN="$WS/out/run"
SERIAL_LOG="$RUN/gui-serial.log"
QEMU_LOG="$RUN/gui-smoke-qemu.log"
QEMU_PID=""

case "$VNC_SCALE" in
    1|2|3|4) ;;
    *) echo "[FAIL] VNC_SCALE must be 1, 2, 3, or 4"; exit 2 ;;
esac

cleanup() {
    if [ -n "$QEMU_PID" ] && kill -0 "$QEMU_PID" 2>/dev/null; then
        kill -TERM -- "-$QEMU_PID" 2>/dev/null || true
        for _ in $(seq 1 20); do
            kill -0 "$QEMU_PID" 2>/dev/null || break
            sleep 0.1
        done
        if kill -0 "$QEMU_PID" 2>/dev/null; then
            kill -KILL -- "-$QEMU_PID" 2>/dev/null || true
        fi
        wait "$QEMU_PID" 2>/dev/null || true
    fi
}
trap cleanup EXIT INT TERM

mkdir -p "$RUN"
truncate -s 0 "$SERIAL_LOG" "$QEMU_LOG"

echo "=== [GUI Smoke Test] Booting QEMU with VNC (timeout: ${TIMEOUT}s) ==="
setsid env DISPLAY_MODE=vnc VNC_DISPLAY=127.0.0.1:0 VNC_SCALE="$VNC_SCALE" LOG="$SERIAL_LOG" \
    bash "$WS/qemu/scripts/run-qemu.sh" >"$QEMU_LOG" 2>&1 &
QEMU_PID=$!

rc=0
python3 "$WS/qemu/tools/vnc-smoke.py" --timeout "$TIMEOUT" \
    --expect-width "$((768 * VNC_SCALE))" --expect-height "$((640 * VNC_SCALE))" || rc=$?

if ! kill -0 "$QEMU_PID" 2>/dev/null; then
    echo "[FAIL] QEMU exited during the GUI smoke test"
    rc=1
fi

if grep -E "FAULT: KERN|WServ fault|stack smashing detected|dumped core" \
        "$SERIAL_LOG" "$QEMU_LOG" >/dev/null 2>&1; then
    echo "[FAIL] Guest fault or emulator crash detected"
    rc=1
fi

if [ "$rc" -ne 0 ]; then
    echo "=== [GUI Smoke Test] Last QEMU output ==="
    tail -40 "$QEMU_LOG"
    echo "=== [GUI Smoke Test FAILED] ==="
    exit "$rc"
fi

echo "=== [GUI Smoke Test SUCCESS] Framebuffer rendering and input verified ==="
