#!/usr/bin/env python3
"""Read result words (PARAM item 0x30 + DRAM diag), then run a reset payload to
re-arm the LOKE session.  One session per invocation (matches the proven
one-session-per-process model, avoiding stale-libusb re-enumeration flakes).

Prints:
  PARAM=0xhhhhhhhh  DRAM0=0xhhhhhhhh DRAM4=0xhhhhhhhh
and writes the same line to the file named by --out (if given).
"""
import argparse
import os
import struct
import sys
import time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import m35_exec as m

PARAM_ITEM_0x30 = 0xF4C758B4 + 0x30 * 4
DRAM_RESULT = 0xE0002000


def run_reset_payload(s):
    payload = open("payload_reset.bin", "rb").read()
    loader_addr = 0xE0001000
    ctx_addr = 0xE0000000
    stack_addr = 0xE0100000
    ctx = bytearray(0x110)
    for off, val in ((0xF0, loader_addr), (0xF8, stack_addr),
                     (0x100, m.MMU_DISABLE), (0x108, m.SPSR_EL1H_MASKED)):
        struct.pack_into("<Q", ctx, off, val)
    stack = struct.pack("<QQQQ", 0, m.RESET_STUB, 0, 0)
    s.enter_compressed()
    cur = 0
    cur = s.write_mem(cur, ctx_addr, bytes(ctx))
    cur = s.write_mem(cur, loader_addr, payload)
    cur = s.write_mem(cur, stack_addr, stack)
    s.write_mem(cur, m.REPLY_PTR, struct.pack("<Q", ctx_addr)[:6])
    s.reset_cursor()
    try:
        s.write_mem(0, m.TX_TRAMPOLINE, struct.pack("<Q", m.CONTEXT_RESTORE))
    except (m.usb.core.USBError, RuntimeError) as e:
        print(f"[readreset] arming ended: {type(e).__name__}", flush=True)
    time.sleep(2)
    try:
        s.cmd(101, 9, timeout=5000)
    except (m.usb.core.USBError, RuntimeError):
        pass
    time.sleep(6)
    try:
        s.cmd(100, 0, timeout=5000)
        print("[readreset] device still answering -> reset did not take", flush=True)
        return 1
    except (m.usb.core.USBError, RuntimeError):
        print("[readreset] device reset -> session re-armed", flush=True)
        return 0


def wait_device(timeout=60):
    t0 = time.time()
    while time.time() - t0 < timeout:
        if m.usb.core.find(idVendor=m.VID, idProduct=m.PID) is not None:
            time.sleep(2)  # let enumeration finish
            return
        time.sleep(1)
    raise SystemExit("device never re-appeared in Download Mode")


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--out", default=None)
    a = ap.parse_args()

    wait_device()
    s = m.open_session(False)
    s.scratch = s.part(b"UL_KEYS")
    s.invoke = s.scratch

    param = struct.unpack("<I", s.read_mem(PARAM_ITEM_0x30, 4))[0]
    dram = s.read_mem(DRAM_RESULT, 8)
    dram0 = struct.unpack("<I", dram[0:4])[0]
    dram4 = struct.unpack("<I", dram[4:8])[0]
    line = f"PARAM={param:#010x} DRAM0={dram0:#010x} DRAM4={dram4:#010x}"
    print(line, flush=True)
    if a.out:
        with open(a.out, "w") as f:
            f.write(line + "\n")

    rc = run_reset_payload(s)
    sys.exit(rc)


if __name__ == "__main__":
    sys.exit(main())
