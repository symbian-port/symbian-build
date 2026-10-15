"""Minimal GDB remote-serial client + QEMU launcher used by the debug tools.

Runs inside the build container (needs only python3), e.g.:

    make -C qemu shell
    python3 /workspace/qemu/tools/probe.py --break 0x80044694 --thread
"""
import os
import socket
import subprocess
import time

WS = os.environ.get("WORKSPACE_DIR", "/workspace")
QEMU_SRC = f"{WS}/repos/oss.FCL.sf.adapt.Qemu"
QEMU_BIN = f"{WS}/out/host/qemu-build/arm-softmmu/qemu-system-arm"
ROM = os.environ.get("ROM", f"{WS}/out/rom/syborg.img")
RUN_DIR = f"{WS}/out/run"
SOCK = "/tmp/qemu-gdb.sock"


def checksum(data):
    return f"{sum(data.encode('latin1')) % 256:02x}"


def send_packet(s, data):
    """Send one RSP packet and return the (decoded) reply body, or None on EOF."""
    s.sendall(f"${data}#{checksum(data)}".encode("latin1"))
    while True:
        ch = s.recv(1)
        if not ch:
            return None
        if ch == b"+":
            continue
        if ch == b"$":
            body = b""
            while True:
                c = s.recv(1)
                if c == b"#":
                    break
                body += c
            s.recv(2)  # checksum
            s.sendall(b"+")
            return body.decode("latin1")


def get_regs(s):
    reg_hex = send_packet(s, "g")
    if not reg_hex or len(reg_hex) < 16 * 8:
        return {}
    regs = {f"R{i}": int.from_bytes(bytes.fromhex(reg_hex[i * 8:(i + 1) * 8]), "little")
            for i in range(16)}
    cpsr_hex = reg_hex[16 * 8 + 8 * 24 + 8:16 * 8 + 8 * 24 + 16]
    if cpsr_hex:
        regs["CPSR"] = int.from_bytes(bytes.fromhex(cpsr_hex), "little")
    return regs


def read_mem(s, addr, length):
    resp = send_packet(s, f"m{addr:x},{length:x}")
    if resp and not resp.startswith("E"):
        return bytes.fromhex(resp)
    return b""


def read_u32(s, addr):
    return int.from_bytes(read_mem(s, addr, 4) or b"\0\0\0\0", "little")


def printable(data):
    return "".join(chr(b) for b in data if 32 <= b < 127)


def launch_qemu(extra=(), stdin=None):
    """Start QEMU halted (-S) with the gdb stub on a unix socket; return Popen."""
    env = dict(os.environ,
               LD_LIBRARY_PATH=f"{WS}/out/host/prefix/lib:" + os.environ.get("LD_LIBRARY_PATH", ""),
               PYTHONDONTWRITEBYTECODE="1")
    os.makedirs(RUN_DIR, exist_ok=True)
    if os.path.exists(SOCK):
        os.remove(SOCK)
    cmd = [QEMU_BIN,
           "-M", f"{QEMU_SRC}/baseport/syborg/syborg.dtb",
           "-kernel", ROM,
           "-L", f"{QEMU_SRC}/symbian-qemu-0.9.1-12/qemu-symbian-svp",
           "-nographic", "-serial", "stdio",
           "-S", "-s", "-p", f"unix:{SOCK},server,nowait", *extra]
    return subprocess.Popen(cmd, cwd=RUN_DIR, env=env, stdin=stdin,
                            stdout=subprocess.PIPE, stderr=subprocess.PIPE)


def connect(timeout=5.0):
    time.sleep(0.3)
    s = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
    s.settimeout(timeout)
    s.connect(SOCK)
    return s
