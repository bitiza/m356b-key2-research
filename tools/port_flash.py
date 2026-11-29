#!/usr/bin/env python3
"""Flash the full BL image set using the M35 MMU-off payload pipeline.

  --set stock     write the stock images back to their own partitions
                  (content-identical, safe validation)
  --set resigned  write the re-signed images (NOT safe without the KEY2 fuse)

Nothing here fuses the key; the fuse is a separate, gated step.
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
    ap.add_argument("--yes", action="store_true")
    a = ap.parse_args()
    base = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))),
                        "m35_bl_full" if a.set == "stock" else "resigned")
    specs = [(os.path.join(base, name), sector, lun) for name, sector, lun in SPEC]
    for path, _, _ in specs:
        if not os.path.exists(path):
            raise SystemExit(f"missing {path}")
    s = m35_exec.Session()
    return s.multi_flash(specs)


if __name__ == "__main__":
    sys.exit(main())
