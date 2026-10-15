#!/usr/bin/env python3
"""Run the ROM under QEMU, stop at a breakpoint and dump CPU/kernel state.

Replaces the one-off scratch/qemu_probe.py and scratch/dump_thread.py scripts.
Run inside the container (`make -C qemu shell`):

    # registers + stack + disassembly-ish words around LR at an address
    probe.py --break 0x800a136c --stack 128 --code-around-lr

    # stop in K::Fault and decode the faulting DThread / DProcess names
    probe.py --break 0x80044694 --thread

Kernel symbol addresses change with every rebuild; look them up in
out/rom/syborg.symbol (or the .map files next to the binaries in
/epoc32/release/armv5/urel) before using a stale address.
"""
import argparse
import sys

import gdbstub as g


def hexdump(base, data, width=16):
    for i in range(0, len(data), width):
        chunk = data[i:i + width]
        print(f"  +0x{i:03x}: {' '.join(f'{b:02x}' for b in chunk):<{width * 3}}  "
              f"{''.join(chr(b) if 32 <= b < 127 else '.' for b in chunk)}")


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawTextHelpFormatter)
    ap.add_argument("--break", dest="bp", required=True, type=lambda x: int(x, 0),
                    help="address of a software breakpoint to run to")
    ap.add_argument("--stack", type=int, default=0, metavar="BYTES", help="dump N bytes at SP")
    ap.add_argument("--code-around-lr", action="store_true", help="dump words around LR")
    ap.add_argument("--thread", action="store_true",
                    help="treat R4 as a DThread* (K::Fault convention) and decode names")
    ap.add_argument("--mem", action="append", default=[], metavar="ADDR:LEN",
                    help="additionally dump LEN bytes at ADDR (repeatable)")
    a = ap.parse_args()

    p = g.launch_qemu()
    try:
        s = g.connect()
        g.send_packet(s, "?")
        print("breakpoint:", g.send_packet(s, f"Z0,{a.bp:x},4"))
        print("stopped:", g.send_packet(s, "c"))

        r = g.get_regs(s)
        for k, v in r.items():
            print(f"  {k:<4} = 0x{v:08x}")
        sp, lr = r.get("R13", 0), r.get("R14", 0)

        if a.stack:
            print(f"\nstack [SP..SP+{a.stack}]")
            data = g.read_mem(s, sp, a.stack)
            for i in range(0, len(data), 4):
                print(f"  [SP+0x{i:02x}] = 0x{int.from_bytes(data[i:i+4], 'little'):08x}")

        if a.code_around_lr:
            print("\ncode around LR")
            data = g.read_mem(s, lr - 32, 64)
            for i in range(0, len(data), 4):
                addr = lr - 32 + i
                print(f"  0x{addr:08x}: 0x{int.from_bytes(data[i:i+4], 'little'):08x}"
                      f"{'  <-- LR' if addr == lr else ''}")

        if a.thread:
            dthread = r.get("R4", 0)
            print(f"\nDThread at 0x{dthread:08x}")
            name = g.read_u32(s, dthread + 0x14)
            print("  thread name:", g.printable(g.read_mem(s, name, 48)) if name else "?")
            dproc = g.read_u32(s, dthread + 0x0c)
            print(f"DProcess at 0x{dproc:08x}")
            pname = g.read_u32(s, dproc + 0x14) if dproc else 0
            print("  process name:", g.printable(g.read_mem(s, pname, 48)) if pname else "?")
            print("\nDThread dump")
            hexdump(dthread, g.read_mem(s, dthread, 512))

        for spec in a.mem:
            addr, ln = spec.split(":")
            addr, ln = int(addr, 0), int(ln, 0)
            print(f"\nmemory 0x{addr:08x} +{ln}")
            hexdump(addr, g.read_mem(s, addr, ln))
    except Exception as e:  # noqa: BLE001 - debugging tool, show anything
        print("error:", e, file=sys.stderr)
        return 1
    finally:
        p.kill()
    return 0


if __name__ == "__main__":
    sys.exit(main())
