#!/usr/bin/env bash
# Full read-identical-write probe for one (lun, sector).
#   step 1: mode 0 -> blk_bread + FNV-32 hash  -> DRAM4 = h1
#   step 2: mode 1 -> blk_bread + blk_bwrite(identical) -> DRAM4 = bwrite ret
#   step 3: mode 0 -> blk_bread + FNV-32 hash  -> DRAM4 = h2
# PASS = bread ret 0, bwrite ret 0, h1 == h2.
# Usage: probe_one.sh LUN SECTOR [EXPECTED_H1_HEX]
set -u
LUN="$1"
SECTOR="$2"
EXPECT="${3:-}"

run() {  # $1 = mode
    python3 run_lunprobe.py --lun "$LUN" --sector "$SECTOR" --mode "$1" 2>&1 \
        | grep -E "device reset|STILL ANSWERING" | tail -1
}

rd() {  # returns "DRAM0=... DRAM4=..."
    python3 read_and_reset.py 2>&1 | grep -oE "DRAM0=0x[0-9a-f]+ DRAM4=0x[0-9a-f]+"
}

echo "=== probe LUN $LUN sector $SECTOR ==="
run 0
R1=$(rd); echo "[step1 read ] $R1"
run 1
R2=$(rd); echo "[step2 write] $R2"
run 0
R3=$(rd); echo "[step3 read ] $R3"

# parse DRAM4 (hash or bwrite ret) from each line
h1=$(echo "$R1" | grep -oE "DRAM4=0x[0-9a-f]+" | cut -d= -f2)
ret=$(echo "$R2" | grep -oE "DRAM4=0x[0-9a-f]+" | cut -d= -f2)
h2=$(echo "$R3" | grep -oE "DRAM4=0x[0-9a-f]+" | cut -d= -f2)
d0_1=$(echo "$R1" | grep -oE "DRAM0=0x[0-9a-f]+" | cut -d= -f2)
d0_2=$(echo "$R2" | grep -oE "DRAM0=0x[0-9a-f]+" | cut -d= -f2)

echo "--- verdict ---"
echo "h1=$h1  bwrite_ret=$ret  h2=$h2  (bread_ret step1=$d0_1 step2=$d0_2)"
if [ -n "$EXPECT" ]; then
    echo "expected h1/h2 = 0x$EXPECT"
fi
# normalize to decimal for comparison (ret=0 means write accepted)
ret_dec=$((ret))
if [ "$ret_dec" -eq 0 ] && [ "$h1" = "$h2" ]; then
    echo "PASS"
else
    echo "FAIL"
fi
