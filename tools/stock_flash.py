#!/usr/bin/env python3
"""Stock-set full flash (content-identical, 12 images, 38 MB) via the MMU-off
payload pipeline.  sboot.bin is written last; fld.bin (LUN1) is written first.

This is the brick-risk operation: success changes nothing, but a driver stall
on fld.bin or sboot.bin is unrecoverable.  Run only after the LUN 1/4 probes
have passed and with explicit operator approval.
"""
import os
import sys
import time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import m35_exec as m

SPEC = [
    ("fld.bin", 0x0, 1),
    ("sboot.bin", 0x14000, 0),
    ("up_param.bin", 0x1C000, 0),
    ("keystorage.bin", 0x20000, 0),
    ("harx.bin", 0x3C400, 0),
    ("dtp.bin", 0x3DC00, 0),
    ("uh.bin", 0x3F400, 0),
    ("vbmeta.img", 0xFD480, 0),
    ("ldfw.img", 0x0, 4),
    ("tzsw.img", 0x4000, 4),
    ("tzar.img", 0x5000, 4),
    ("ssp.img", 0x8000, 4),
]
STOCK_DIR = os.path.join(os.path.dirname(os.path.abspath(__file__)), "m35_bl_full")


def main():
    specs = [(os.path.join(STOCK_DIR, n), sec, lun) for n, sec, lun in SPEC]
    for path, _, _ in specs:
        if not os.path.exists(path):
            raise SystemExit(f"missing {path}")
    # sanity: payloads present
    for p in ("payload_writeonly.bin",):
        if not os.path.exists(p):
            raise SystemExit(f"missing payload {p}")

    print(f"[stockflash] {len(specs)} images, "
          f"payload=payload_writeonly.bin (write-only, abort-on-error)", flush=True)

    s = m.open_session(False)
    s.scratch = s.part(b"UL_KEYS")
    s.invoke = s.scratch
    print(f"[ok] scratch dev={s.scratch[0]} id={s.scratch[1]}", flush=True)

    rc = s.multi_flash(specs, matched=True, writeonly=True)
    print(f"[stockflash] rc={rc} (0 = payload executed; device should reset "
          f"back to Download Mode)", flush=True)
    # after multi_flash the device has reset; give it a moment to re-enumerate
    time.sleep(8)
    sys.exit(rc)


if __name__ == "__main__":
    sys.exit(main())
