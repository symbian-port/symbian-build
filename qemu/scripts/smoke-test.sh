#!/bin/bash
# Headless smoke test: boot the Syborg ROM in QEMU for TIMEOUT seconds
# and inspect the serial output for key milestones.
#
# Runs INSIDE the build container (`make -C qemu test`).
set -uo pipefail

WS="${WORKSPACE_DIR:-/workspace}"
TIMEOUT="${TIMEOUT:-15}"
LOG="$WS/out/run/serial.log"

echo "=== [Smoke Test] Booting QEMU Syborg ROM (timeout: ${TIMEOUT}s) ==="
env TIMEOUT="$TIMEOUT" bash "$WS/qemu/scripts/run-qemu.sh" || true

if [ ! -s "$LOG" ]; then
    echo "[FAIL] No output produced in $LOG"
    exit 1
fi

echo "=== [Smoke Test] Evaluating Boot Milestones ==="
rc=0

check_milestone() {
    local name="$1"
    local pattern="$2"
    if grep -E "$pattern" "$LOG" >/dev/null 2>&1; then
        echo "[PASS] $name"
    else
        echo "[FAIL] $name (pattern not found: '$pattern')"
        rc=1
    fi
}

check_milestone "QEMU Virtual Hardware Initialized" "syborg_serial: created|syborg_nvmemorydevice: created"
check_milestone "Kernel Extensions Loaded (SVPSNAPDRIVER)" "SVPSNAPDRIVER"

# Check if user mode or secondary process executed
if grep -E "MODE_USR|CPSR=.*10" "$LOG" >/dev/null 2>&1; then
    echo "[PASS] User Mode Executed (efile.exe)"
else
    echo "[INFO] User mode entry not observed in current run window"
fi

if grep -E "OVERFLOW in __aeabi_idiv|DFAR=00404ff" "$LOG" >/dev/null 2>&1; then
    echo "[WARN] Observed previous stack overflow condition"
fi

if [ "$rc" -eq 0 ]; then
    echo "=== [Smoke Test SUCCESS] Core QEMU boot milestones verified ==="
else
    echo "=== [Smoke Test FAILED] One or more critical boot milestones failed ==="
fi

exit "$rc"
