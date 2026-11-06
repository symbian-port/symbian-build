#!/bin/bash
# Cold-boot the reduced full system: launch Deform and WeatherInfo in their own
# boots, run every other application in turn in one boot, then check a
# cold/warm pair on one persistent drive.
set -uo pipefail

WS="${WORKSPACE_DIR:-/workspace}"
TIMEOUT="${TIMEOUT:-180}"
VNC_SCALE="${VNC_SCALE:-2}"
ROOT="$WS/out/run/system-test"

case "$VNC_SCALE" in 1|2|3|4) ;; *) echo "[FAIL] invalid VNC_SCALE"; exit 2 ;; esac

# shellcheck source=system-qemu.sh
source "$WS/qemu/scripts/system-qemu.sh"

WEATHER_PID=""
cleanup_weather() {
    if [ -n "$WEATHER_PID" ] && kill -0 "$WEATHER_PID" 2>/dev/null; then
        kill -TERM "$WEATHER_PID" 2>/dev/null || true
        wait "$WEATHER_PID" 2>/dev/null || true
    fi
    WEATHER_PID=""
}

cleanup_all() {
    cleanup
    cleanup_weather
}

trap cleanup_all EXIT INT TERM

mkdir -p "$ROOT"
python3 "$WS/qemu/tools/weather-server.py" --host 0.0.0.0 --port 8080 > "$ROOT/weather-server.log" 2>&1 &
WEATHER_PID=$!
sleep 0.5

run_case() { # name qemu-timeout system-vnc-smoke.py-options...
    local name="$1" qemu_timeout="$2"
    local run="$ROOT/$name"
    local serial="$run/serial.log"
    local qemu_log="$run/qemu.log"
    local rc=0
    shift 2
    cleanup
    # This path is test-owned and mode-specific; deleting it guarantees a fresh
    # NVMemory image without touching the persistent interactive system drive.
    rm -rf "$run"
    mkdir -p "$run"
    echo "=== [System Smoke] cold boot: $name ==="
    start_system_qemu "$run" "$serial" "$qemu_log" "$qemu_timeout"

    python3 "$WS/qemu/tools/system-vnc-smoke.py" --timeout "$TIMEOUT" \
        --scale "$VNC_SCALE" --serial-log "$serial" "$@" || rc=$?

    for milestone in SSM FBSERV WSERV APPARC AKNCAPSERVER; do
        grep -q "\[SYBORGBOOT\] $milestone READY" "$serial" || {
            echo "[FAIL] missing boot milestone: $milestone"; rc=1; }
    done
    grep -q '\[SYBORGSHELL\] READY' "$serial" || {
        echo "[FAIL] missing launcher READY marker"; rc=1; }
    # Otherwise the launcher only appears after SplashScreen's 2-minute timeout.
    grep -q '\[SYBORGSHELL\] splash shutdown err=0' "$serial" || {
        echo "[FAIL] launcher did not dismiss SplashScreen"; rc=1; }
    # EikSrv reports "Program closed" when an application thread dies.
    if grep -E 'FAULT: KERN|KERN-EXEC|WServ fault|failed critical|Panic|dumped core|Program closed' \
            "$serial" "$qemu_log" >/dev/null 2>&1; then
        echo "[FAIL] guest fault, panic, or failed critical command detected"
        rc=1
    fi
    if ! kill -0 "$QEMU_PID" 2>/dev/null; then
        echo "[FAIL] QEMU exited during $name test"
        rc=1
    fi
    if [ "$rc" -ne 0 ]; then
        tail -60 "$qemu_log"
        return "$rc"
    fi
    cleanup
}

run_case deform "$TIMEOUT" --caption deform --ready-marker '[DEFORM] READY' || exit $?
run_case weather "$TIMEOUT" --caption weatherinfo \
    --ready-marker '[WEATHERINFO] READY online=1' --options-menu || exit $?

# Each entry is launched from the keyboard, checked, and closed with its right
# softkey. TIMEOUT is the budget for each application, so QEMU gets one more
# budget for the boot.
SEQUENCE=(
    'deform|[DEFORM] READY'
    'weatherinfo|[WEATHERINFO] READY online=1'
    'pathstroke|[PATHSTROKE] READY'
    'gradients|[GRADIENTS] READY'
    'raycasting|[RAYCASTING] READY'
    'animatedtiles|[ANIMATEDTILES] READY'
    'padnavigator|[PADNAVIGATOR] READY'
    'blurpicker|[BLURPICKER] READY'
    'tetrix|[TETRIX] READY'
    'Noughts and Crosses|[NOUGHTSANDCROSSES] READY'
    'HelloWorld|[HELLOWORLDBASIC] READY'
    'System Info|[SYSTEMINFO] READY'
)
sequence_args=()
for entry in "${SEQUENCE[@]}"; do
    sequence_args+=(--sequence "$entry")
done
run_case apps "$((TIMEOUT * (${#SEQUENCE[@]} + 1)))" "${sequence_args[@]}" || exit $?

WARM_RUN="$ROOT/warm"
rm -rf "$WARM_RUN"
for pass in cold warm; do
    cleanup
    mkdir -p "$WARM_RUN"
    truncate -s 0 "$WARM_RUN/serial.log" "$WARM_RUN/qemu-$pass.log"
    echo "=== [System Smoke] $pass boot of persistent test drive ==="
    start_system_qemu "$WARM_RUN" "$WARM_RUN/serial.log" "$WARM_RUN/qemu-$pass.log"
    python3 "$WS/qemu/tools/system-vnc-smoke.py" --timeout "$TIMEOUT" \
        --scale "$VNC_SCALE" --serial-log "$WARM_RUN/serial.log" --launcher-only || {
        tail -60 "$WARM_RUN/qemu-$pass.log"; exit 1; }
    cleanup
done

echo "=== [System Smoke SUCCESS] full UI boot, ${#SEQUENCE[@]} applications launched and exited ==="
