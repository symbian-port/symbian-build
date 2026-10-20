# Shared full-system QEMU launch and teardown for the scripts that drive the
# system ROM over VNC (system-smoke-test.sh, system-latency.sh). Source it
# with WS and VNC_SCALE set, then:
#
#   trap cleanup EXIT INT TERM
#   start_system_qemu <run-dir> <serial-log> <qemu-log> [qemu-timeout]
#   ... drive 127.0.0.1:5900 ...
#   cleanup
#
# Extra variables for run-qemu.sh (QEMU_ARGS, QEMU_PCSAMPLE, ...) are passed
# through the environment.

QEMU_PID=""

cleanup() {
    if [ -n "$QEMU_PID" ] && kill -0 "$QEMU_PID" 2>/dev/null; then
        kill -TERM -- "-$QEMU_PID" 2>/dev/null || true
        for _ in $(seq 1 20); do
            kill -0 "$QEMU_PID" 2>/dev/null || break
            sleep 0.1
        done
        kill -KILL -- "-$QEMU_PID" 2>/dev/null || true
        wait "$QEMU_PID" 2>/dev/null || true
        # The wrapper shell exits first; QEMU itself can still hold the VNC
        # port while it tears down, so wait for the whole process group.
        for _ in $(seq 1 50); do
            kill -0 -- "-$QEMU_PID" 2>/dev/null || break
            sleep 0.1
        done
    fi
    QEMU_PID=""
}

# Boot the system ROM in its own process group so cleanup can stop QEMU, its
# timeout wrapper and the serial tee together.
start_system_qemu() { # run-dir serial-log qemu-log [qemu-timeout]
    local run="$1" serial="$2" qemu_log="$3"
    local timeout_env=()
    [ -n "${4:-}" ] && timeout_env=(TIMEOUT="$4")
    setsid env DISPLAY_MODE=system RUN_DIR="$run" LOG="$serial" "${timeout_env[@]}" \
        VNC_DISPLAY=127.0.0.1:0 VNC_SCALE="$VNC_SCALE" \
        bash "$WS/qemu/scripts/run-qemu.sh" >"$qemu_log" 2>&1 &
    QEMU_PID=$!
}
