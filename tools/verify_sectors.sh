#!/usr/bin/env bash
# Verify flashed sectors match expected stock hashes.
# Usage: verify_sectors.sh "LUN SECTOR EXPECT_HEX" ...
set -u

for spec in "$@"; do
    read -r LUN SECTOR EXPECT <<<"$spec"
    echo "=== verify LUN $LUN sector $SECTOR (expect 0x$EXPECT) ==="
    python3 run_lunprobe.py --lun "$LUN" --sector "$SECTOR" --mode 0 2>&1 \
        | grep -E "device reset|STILL ANSWERING" | tail -1
    R=$(python3 read_and_reset.py 2>&1 | grep -oE "DRAM0=0x[0-9a-f]+ DRAM4=0x[0-9a-f]+")
    H=$(echo "$R" | grep -oE "DRAM4=0x[0-9a-f]+" | cut -d= -f2)
    echo "  got hash=$H expected=0x$EXPECT -> $([ "$H" = "0x$EXPECT" ] && echo MATCH || echo MISMATCH)"
done
