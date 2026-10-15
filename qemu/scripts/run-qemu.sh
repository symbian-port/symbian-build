#!/bin/bash
# Boot the Syborg ROM image in the patched QEMU, headless, serial on stdio.
# Runs INSIDE the symbian-build container (see `make -C qemu run`).
#
# Environment overrides:
#   ROM        ROM image to boot            (default out/rom/syborg.img)
#   TIMEOUT    kill QEMU after N seconds    (default: run until Ctrl-A X / forever)
#   QEMU_ARGS  extra qemu-system-arm flags  (e.g. "-d in_asm -D qemu-trace.log",
#                                            "-S -s" to wait for gdb on :1234)
#   LOG        also tee serial output here  (default out/run/serial.log)
set -uo pipefail
umask 000

WS="${WORKSPACE_DIR:-/workspace}"
SRC="$WS/repos/oss.FCL.sf.adapt.Qemu"
QSRC="$SRC/symbian-qemu-0.9.1-12"
QEMU="$WS/out/host/qemu-build/arm-softmmu/qemu-system-arm"
ROM="${ROM:-$WS/out/rom/syborg.img}"
RUN="$WS/out/run"
LOG="${LOG:-$RUN/serial.log}"

[ -x "$QEMU" ] || { echo "[!] $QEMU missing: run 'make -C qemu qemu'"; exit 1; }
[ -f "$ROM" ]  || { echo "[!] $ROM missing: run 'make -C qemu rom'"; exit 1; }

# The nvmemory plugin creates ./nvmemory/syborg_system.img relative to the CWD,
# so give the emulator its own run directory instead of polluting the repo root.
mkdir -p "$RUN"
cd "$RUN"

export LD_LIBRARY_PATH="$WS/out/host/prefix/lib${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
export PYTHONDONTWRITEBYTECODE=1   # plugins live in the source tree; don't litter it with .pyc

CMD=("$QEMU"
     -M "$SRC/baseport/syborg/syborg.dtb"
     -kernel "$ROM"
     -L "$QSRC/qemu-symbian-svp"
     -nographic -serial stdio)
# shellcheck disable=SC2206
[ -n "${QEMU_ARGS:-}" ] && CMD+=($QEMU_ARGS)

if [ -n "${TIMEOUT:-}" ]; then
    timeout --foreground "$TIMEOUT" "${CMD[@]}" 2>&1 | tee "$LOG"
else
    "${CMD[@]}" 2>&1 | tee "$LOG"
fi
exit 0
