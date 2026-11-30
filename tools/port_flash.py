#!/usr/bin/env python3
"""Flash the full BL image set using the M35 MMU-off payload pipeline.

  --set stock     write the stock images back to their own partitions
                  (content-identical, safe end-to-end validation)
  --set resigned  write the re-signed images (NOT safe without the KEY2 fuse)

Nothing here fuses the key; the fuse is a separate, gated step.

The payload is write-only by default.  MMU-off blk_bread immediately after
blk_bwrite crashes the block driver (KEY2_FUSE_ANALYSIS.md section 21), so
verification is either pre-flash in DRAM or a separate host-side read session.
--verify enables the payload's readback phase for research only.
"""
import argparse
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
import m35_exec
from images_spec import SPEC


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--set", choices=("stock", "resigned"), default="stock")
    ap.add_argument("--verify", action="store_true",
                    help="enable the in-payload readback phase (may crash)")
    ap.add_argument("--yes", action="store_true")
    a = ap.parse_args()

    if a.set == "resigned" and not a.yes:
        raise SystemExit(
            "refusing to write resigned images without --yes; they only boot "
            "after the KEY2 fuse, so this is a brick unless fuse+flash are done "
            "in one gated session")

    base = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))),
                        "m35_bl_full" if a.set == "stock" else "resigned")
    specs = [(os.path.join(base, name), sector, lun) for name, sector, lun in SPEC]
    for path, _, _ in specs:
        if not os.path.exists(path):
            raise SystemExit(f"missing {path}")

    print(f"[port_flash] set={a.set} images={len(specs)} "
          f"verify={'on' if a.verify else 'off'}", flush=True)
    if a.set == "resigned":
        print("[port_flash] WARNING: resigned set requires the KEY2 fuse first",
              flush=True)

    s = m35_exec.Session()
    return s.multi_flash(specs, matched=True, verify=a.verify)


if __name__ == "__main__":
    sys.exit(main())
