#!/bin/bash
# Boot a Syborg ROM in headless or VNC mode with serial diagnostics on stdio.
# Runs INSIDE the symbian-build container (see `make -C qemu run`).
#
# Environment overrides:
#   DISPLAY_MODE  headless, vnc, or system   (default headless)
#   ROM           ROM image to boot           (default selected by display mode)
#   VNC_DISPLAY   QEMU VNC listen address     (default :0, container port 5900)
#   VNC_SCALE     integer framebuffer zoom     (default 2, range 1..4)
#   SYBORG_FB_*   framebuffer width/height overrides (system defaults 640x480)
#   TIMEOUT       kill QEMU after N seconds   (default: run until stopped)
#   QEMU_ARGS     extra qemu-system-arm flags (e.g. "-S -s")
#   LOG           also tee serial output here (mode-specific default)
#   RUN_DIR       QEMU working directory (mode-specific default)
set -uo pipefail
umask 000

WS="${WORKSPACE_DIR:-/workspace}"
SRC="$WS/repos/oss.FCL.sf.adapt.Qemu"
QSRC="$SRC/symbian-qemu-0.9.1-12"
QEMU="$WS/out/host/qemu-build/arm-softmmu/qemu-system-arm"
RUN_ROOT="$WS/out/run"
DISPLAY_MODE="${DISPLAY_MODE:-headless}"

case "$DISPLAY_MODE" in
    headless)
        RUN="${RUN_DIR:-$RUN_ROOT}"
        ROM="${ROM:-$WS/out/rom/syborg.img}"
        LOG="${LOG:-$RUN/serial.log}"
        ;;
    vnc)
        RUN="${RUN_DIR:-$RUN_ROOT}"
        ROM="${ROM:-$WS/out/rom/syborg-gui.img}"
        LOG="${LOG:-$RUN/gui-serial.log}"
        VNC_DISPLAY="${VNC_DISPLAY:-:0}"
        VNC_SCALE="${VNC_SCALE:-2}"
        case "$VNC_SCALE" in
            1|2|3|4) ;;
            *) echo "[!] Invalid VNC_SCALE '$VNC_SCALE' (expected 1, 2, 3, or 4)"; exit 2 ;;
        esac
        case "$VNC_DISPLAY" in
            *,scale=*) ;;
            *) VNC_DISPLAY="$VNC_DISPLAY,scale=$VNC_SCALE" ;;
        esac
        ;;
    system)
        RUN="${RUN_DIR:-$RUN_ROOT/system}"
        ROM="${ROM:-$WS/out/rom/syborg-system.img}"
        LOG="${LOG:-$RUN/serial.log}"
        # Avkon's largest landscape layout in the released sources is VGA.
        # Match the hardware framebuffer to it so application windows, status
        # panes and softkeys cover the same display instead of a 640x480
        # layout floating at the top-left of a 768x640 framebuffer.
        export SYBORG_FB_WIDTH="${SYBORG_FB_WIDTH:-640}"
        export SYBORG_FB_HEIGHT="${SYBORG_FB_HEIGHT:-480}"
        VNC_DISPLAY="${VNC_DISPLAY:-:0}"
        VNC_SCALE="${VNC_SCALE:-2}"
        case "$VNC_SCALE" in
            1|2|3|4) ;;
            *) echo "[!] Invalid VNC_SCALE '$VNC_SCALE' (expected 1, 2, 3, or 4)"; exit 2 ;;
        esac
        case "$VNC_DISPLAY" in
            *,scale=*) ;;
            *) VNC_DISPLAY="$VNC_DISPLAY,scale=$VNC_SCALE" ;;
        esac
        ;;
    *)
        echo "[!] Invalid DISPLAY_MODE '$DISPLAY_MODE' (expected headless, vnc, or system)"
        exit 2
        ;;
esac

[ -x "$QEMU" ] || { echo "[!] $QEMU missing: run 'make -C qemu qemu'"; exit 1; }
if [ ! -f "$ROM" ]; then
    case "$DISPLAY_MODE" in
        vnc) target=rom-gui ;;
        system) target=rom-system ;;
        *) target=rom ;;
    esac
    echo "[!] $ROM missing: run 'make -C qemu $target'"
    exit 1
fi

# The nvmemory plugin creates ./nvmemory/syborg_system.img relative to the CWD,
# so give the emulator its own run directory instead of polluting the repo root.
mkdir -p "$RUN"
cd "$RUN"

export LD_LIBRARY_PATH="$WS/out/host/prefix/lib${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
export PYTHONDONTWRITEBYTECODE=1   # plugins live in the source tree; don't litter it with .pyc

CMD=("$QEMU"
     -M "$SRC/baseport/syborg/syborg.dtb"
     -kernel "$ROM"
     -L "$QSRC/qemu-symbian-svp")

if [ "$DISPLAY_MODE" = vnc ] || [ "$DISPLAY_MODE" = system ]; then
    CMD+=(-vnc "$VNC_DISPLAY" -monitor null -parallel null -serial stdio)
    echo "=== [QEMU] VNC framebuffer enabled on $VNC_DISPLAY ==="
else
    CMD+=(-nographic -serial stdio)
fi

WEATHER_PID=""
cleanup_weather() {
    if [ -n "$WEATHER_PID" ] && kill -0 "$WEATHER_PID" 2>/dev/null; then
        kill -TERM "$WEATHER_PID" 2>/dev/null || true
        wait "$WEATHER_PID" 2>/dev/null || true
    fi
}

if [ "$DISPLAY_MODE" = system ]; then
    CMD+=(-net nic,model=virtio-net -net user)
    # Start the host mock weather service in the background if port 8080 is not already bound
    if ! python3 -c "import socket; s = socket.socket(); s.connect(('127.0.0.1', 8080)); s.close()" 2>/dev/null; then
        python3 "$WS/qemu/tools/weather-server.py" --host 0.0.0.0 --port 8080 > "$RUN/weather-server.log" 2>&1 &
        WEATHER_PID=$!
        trap cleanup_weather EXIT INT TERM
    fi
fi
# shellcheck disable=SC2206
[ -n "${QEMU_ARGS:-}" ] && CMD+=($QEMU_ARGS)

if [ -n "${TIMEOUT:-}" ]; then
    timeout --foreground "$TIMEOUT" "${CMD[@]}" 2>&1 | tee "$LOG"
else
    "${CMD[@]}" 2>&1 | tee "$LOG"
fi
exit 0
