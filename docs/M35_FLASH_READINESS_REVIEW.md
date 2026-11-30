# Samsung M35 / s5e8835 Flash-Readiness Review

**Target**: Samsung Galaxy M35 5G (`SM-M356B`), Exynos 1380 (`s5e8835`), Firmware `M356BXXU8DZE3` (`sboot.bin` LK base `0xf4800000`).  
**Status**: Read-Only Safety Review. **Production Flashing: NO-GO. KEY2 Fuse: Untouched.**  
**Base Commit**: `2f33232` (origin/master).

---

## 1. Executive Summary & Project Status

This document provides a comprehensive, read-only flash-readiness assessment of the proposed 12-image bootloader write pipeline on the Samsung Galaxy M35 5G (`SM-M356B`).

### Project Status Matrix:
| Area | Status | Evidence / Basis |
| :--- | :---: | :--- |
| **38 MB Bulk Staging** | **Hardware-Verified** | Two-request split (`0x1AF0000` + `0xA10000`), byte-exact in DRAM |
| **74-Chunk In-Device Check** | **Hardware-Verified** | `payload_verifybundle.S` matched all 74 chunks pre-reset |
| **Opcode `0x67` Semantics** | **Static Disassembly** | `0x67 sub 0` wipes DRAM; `sub 1` normal reboot; table is 16-bit offsets |
| **DZE3 PIT Mapping** | **Verified** | 12/12 images match start sector (`block_start × 8`) and LUN |
| **Partition Containment** | **Verified** | All 12 images fit within partition boundaries; margins confirmed positive |
| **Partial-Sector Semantics** | **Verified (Static)** | Host zero-pads to 512B; LK block layer (`0xf490d7ec`) does RMW if unaligned |
| **Flash Verification Buffer** | **DEFECTIVE (Fixed)** | Old `0xC6000000` collided with staged data; opt-in buffer required |
| **UFS Read-After-Write** | **KNOWN FAILURE** | MMU-off `blk_bread` after `blk_bwrite` crashes block driver |
| **Write-Error Handling** | **DEFECTIVE (Fixed)** | Old loop did not abort; fail-closed abort required |
| **Reset & Recovery** | **INSUFFICIENT** | `INFORM3` cannot recover a corrupted bootloader |
| **Production Flashing** | **NO-GO** | Blocked until all non-destructive gates are satisfied |
| **KEY2 OTP Fuse** | **UNTOUCHED** | Strict milestone separation; never run during testing |

> [!IMPORTANT]
> The automated test suite (64 passing tests, run with `python3 -m unittest discover -s tools -p 'test_*.py'`) validates protocol state machine models, table descriptor formatting, split-budget calculations, and synthetic payload generation. It does **not** validate hardware UFS driver stability, flash write safety, or production recovery.

---

## 2. Corrected Staging Memory Map & Exact Address Reconciliation

Earlier working notes contained arithmetic discrepancies resulting from conflating raw file bytes, sector-padded bytes, 512 KiB block allocations, and different buffer bases (`0xC5000000`, `0xC5260000`, and `0xC5300000`).

### The Three Quantities Distinguished:

```
[0xC5300000] -------------------------------------------------------------
  |  Raw Payload Extent: 38,740,824 bytes (0x024F2358)                   |
  |  -> Ends at 0xC77F2358                                               |
  +----------------------------------------------------------------------+
  |  Host 512B-Padded Extent: 38,741,504 bytes (0x024F2600)             |
  |  -> Ends at 0xC77F2600 (+680 bytes of zero padding across 4 images)  |
  +----------------------------------------------------------------------+
  |  V3 74-Block Allocation: 38,797,312 bytes (0x02500000)               |
  |  -> Ends at 0xC7800000 (+55,808 bytes trailing block padding)        |
[0xC7800000] -------------------------------------------------------------
```

1. **Actual Raw Concatenated Image Bytes**:
   - Total: **38,740,824 bytes** (`0x024F2358`, ~36.9461 MiB).
   - Interval: `0xC5300000 .. 0xC77F2358`.
2. **Host Sector-Padded Staging Extent** (`tools/m35_exec.py`):
   - Every image is zero-padded to a 512-byte sector boundary before staging.
   - Padded additions: `up_param.bin` (+240B), `uh.bin` (+88B), `vbmeta.img` (+112B), `tzar.img` (+240B) = **+680 bytes** (`0x2A8`).
   - Padded Total: **38,741,504 bytes** (`0x024F2600`, ~36.9468 MiB).
   - Exact interval occupied by staged images: `0xC5300000 .. 0xC77F2600`.
3. **V3 Transport Request Extent** (Two-Request Split):
   - Block granularity is 512 KiB (`0x80000`).
   - `ceil(38,741,504 / 524,288) = 74` blocks = **38,797,312 bytes** (`0x02500000`, exactly 37.0000 MiB).
   - Request 1: `0x1AF0000` (28,246,016 bytes, budget 27) $\to$ `0xC5300000 .. 0xC6DF0000`.
   - Request 2: `0xA10000` (10,551,296 bytes, budget 11) $\to$ `0xC6DF0000 .. 0xC7800000`.
   - End address: `0xC5300000 + 0x2500000 = 0xC7800000`.
   - *Errata Note*: Earlier notes citing `0xC7A60000` resulted from adding `0x2800000` to `0xC5260000`. The true buffer ceiling is `0xC7800000`.

### Exact Verification Buffer Memory Collision:
In the legacy `payload_multiflash.S`, the verify buffer was hardcoded to `0xC6000000`.
- `up_param.bin` resides at `0xC5F00000 .. 0xC61EBC00`.
- `0xC6000000` is exactly offset `+0x100000` (1 MiB) into `up_param.bin`.
- When Phase 2 read back `fld.bin` (4 MiB) into `0xC6000000`, it stomped across:
  - `0xC6000000 .. 0xC61EBC00`: Trailing 1,967 KiB of `up_param.bin`
  - `0xC61EBC00 .. 0xC626BC00`: All 512 KiB of `keystorage.bin`
  - `0xC626BC00 .. 0xC6400000`: First 1,617 KiB of `harx.bin`
- **Result**: Immediate DRAM corruption of the source payload before those images were even verified.

---

## 3. Complete PIT-to-Image Table & Sector Alignment Semantics

Cross-referenced against `work/device.pit` (`0x12349876`, 49 partitions) and `images_spec.py`:

| # | Image Name | Partition | LUN | Start Block (`4KB`) | Start Sector (`512B`) | Raw Size (Bytes) | 512-Padded Size | Partition Capacity | Partition Margin |
|:---:|:---|:---|:---:|:---:|:---:|:---:|:---:|:---:|:---:|
| 1 | `fld.bin` | `FLD` | 1 | `0x000000` | `0x000000` | 4,194,304 | `0x400000` | `0x400000` (4 MiB) | **0 bytes** |
| 2 | `sboot.bin` | `BOOTLOADER` | 0 | `0x002800` | `0x014000` | 8,388,608 | `0x800000` | `0x800000` (8 MiB) | **0 bytes** |
| 3 | `up_param.bin` | `UP_PARAM` | 0 | `0x003800` | `0x01c000` | 3,062,544 | `0x2ebc00` | `0x800000` (8 MiB) | **+5,201.0 KiB** |
| 4 | `keystorage.bin`| `KEYSTORAGE` | 0 | `0x004000` | `0x020000` | 524,288 | `0x080000` | `0x080000` (512 KiB)| **0 bytes** |
| 5 | `harx.bin` | `HARX` | 0 | `0x007880` | `0x03c400` | 3,145,728 | `0x300000` | `0x300000` (3 MiB) | **0 bytes** |
| 6 | `dtp.bin` | `DRM_PLUGIN` | 0 | `0x007b80` | `0x03dc00` | 2,097,152 | `0x200000` | `0x300000` (3 MiB) | **+1,024.0 KiB** |
| 7 | `uh.bin` | `UH` | 0 | `0x007e80` | `0x03f400` | 294,312 | `0x047e00` | `0x200000` (2 MiB) | **+1,760.5 KiB** |
| 8 | `vbmeta.img` | `VBMETA` | 0 | `0x01fa90` | `0x0fd480` | 10,128 | `0x002800` | `0x010000` (64 KiB) | **+54.0 KiB** |
| 9 | `ldfw.img` | `LDFW` | 4 | `0x000000` | `0x000000` | 8,388,608 | `0x800000` | `0x800000` (8 MiB) | **0 bytes** |
| 10 | `tzsw.img` | `TZSW` | 4 | `0x000800` | `0x004000` | 2,097,152 | `0x200000` | `0x200000` (2 MiB) | **0 bytes** |
| 11 | `tzar.img` | `TZAR` | 4 | `0x000a00` | `0x005000` | 5,767,952 | `0x580400` | `0x600000` (6 MiB) | **+511.0 KiB** |
| 12 | `ssp.img` | `SSP` | 4 | `0x001000` | `0x008000` | 770,048 | `0x0bc000` | `0x100000` (1 MiB) | **+272.0 KiB** |

### Partial-Sector Write Semantics:
Static disassembly of LK generic block layer write `0xf490d7ec` and SCSI `WRITE_10` (`0xf4833a7c`):
1. **SCSI Hardware Constraint**: The underlying UFS/SCSI controller does **not** support byte-level partial-sector writes. Command Descriptor Block (CDB) byte 0 is `0x2A` (`WRITE_10`), and bytes 7-8 specify transfer length strictly in **whole logical blocks (sectors)**.
2. **LK Block Driver Handling**:
   - `0xf490d81c..0xf490d820`: Computes `w11 = ((byte_count - 1) >> 9) + 1` = `ceil(byte_count / 512)`.
   - `0xf490d900`: Checks alignment `w8 = offset % block_size`.
   - If an unaligned write is attempted (`w8 != 0`), the driver performs a **read-modify-write (RMW)**: reads the full sector into a stack buffer via `scsi_read_10` (`0xf48338e0`), copies the unaligned payload bytes with `memcpy`, and writes the full 512-byte sector back via `scsi_write_10` (`0xf4833a7c`).
3. **Host-Side Zero-Padding**:
   - In `tools/m35_exec.py` (`multi_flash`), the host zero-pads every image to a multiple of 512 bytes prior to staging (`len(data) % 512`).
   - Every chunk transfer length passed to `blk_bwrite` is therefore a clean multiple of 512 bytes (`w8 == 0`), bypassing RMW.
4. **Tail Safety Guarantee**:
   - All four non-512-aligned images (`up_param.bin`, `uh.bin`, `vbmeta.img`, `tzar.img`) have substantial unused partition tail capacity (+54 KiB to +5,201 KiB).
   - Writing the zero-padded final sector terminates thousands of sectors before the next partition boundary. Adjacent partition data cannot be overwritten.

---

## 4. Static Call-Graph Review of Write & Read Paths

```
========================================================================================
WRITE CALL GRAPH:
========================================================================================
blk_bwrite(buf, lun, sector, count)  @ 0xf48474f0
  |
  +--> 0xf484751c: bl 0xf4847164  [bdev_get]
  |      |
  |      +--> checks [0xf4c745f8] (device type: SCSI/UFS vs eMMC)
  |      +--> formats device string "scsi" + lun at sp
  |      +--> 0xf4847224: bl 0xf490c11c  [bio_open]
  |             +--> searches linked list at 0xf49e5908
  |             +--> increments bdev->refcount ([x0, #0x10])
  |             +--> returns bdev struct pointer
  |
  +--> 0xf4847524: ldr x8, [bdev, #0xb0]  -> invokes generic bdev write
         |
         +--> 0xf490d7ec: [generic_bdev_write]
                |
                +--> calculates sector count: w11 = ((count - 1) >> 9) + 1
                +--> checks sector alignment: w8 = sector % block_size
                |
                +--> [if unaligned]: RMW Path
                |      +--> blr [bdev, #0xc0] (0xf48338e0: scsi_read_10) into stack buf
                |      +--> bl 0xf485b81c (memcpy) payload into stack buf
                |      +--> blr [bdev, #0xc8] (0xf4833a7c: scsi_write_10) count = 1
                |
                +--> [if aligned]: Direct SCSI Path
                       +--> 0xf4833a7c: [scsi_write_10]
                              +--> builds SCSI CDB: CDB[0]=0x2A, CDB[2..5]=LBA, CDB[7..8]=sectors
                              +--> DMA transfer size: mul w8, block_size, sectors
                              +--> blr [host, #0x150] (UFS host controller execute)
  |
  +--> 0xf484754c: bl 0xf490c1a8  [bio_close]
         +--> decrements bdev->refcount, releases lock
         +--> returns w0 = 0 (OK) or error code

========================================================================================
READ CALL GRAPH:
========================================================================================
blk_bread(buf, lun, sector, count)  @ 0xf48472f4
  |
  +--> 0xf4847320: bl 0xf4847164  [bdev_get]
  |      +--> bio_open("scsi<lun>")
  |
  +--> 0xf4847328: ldr x8, [bdev, #0xa8]  -> invokes generic bdev read
         |
         +--> 0xf490d420: [generic_bdev_read]
                +--> 0xf48338e0: [scsi_read_10]
                       +--> builds SCSI CDB: CDB[0]=0x28, CDB[2..5]=LBA, CDB[7..8]=sectors
                       +--> blr [host, #0x150] (UFS host controller execute)
  |
  +--> 0xf4847350: bl 0xf490c1a8  [bio_close]
```

### Root Cause of MMU-Off Read-After-Write Crash:
In MMU-off mode (`CurrentEL = 1`, `SCTLR_EL1.M = 0`, `C = 0`), data caches are bypassed. However, the UFS host controller utilizes internal DMA descriptor rings and completion mailboxes configured during LK boot under cacheable memory attributes. Executing `blk_bwrite` leaves uncommitted DMA transaction state in the controller; a subsequent `blk_bread` immediately afterwards hangs on descriptor ring synchronization or faults the hardware controller.

---

## 5. Architectural Specification (Replacing "Atomic Pipeline")

Writing across 12 physical UFS partitions is non-transactional. A failure halfway through cannot roll back flash. The engineering specification must enforce the following five principles:

```
[ PRECONDITION VALIDATION ]
All images, signatures, hashes, tables verified pre-flash in DRAM
           |
           v
[ FAIL-CLOSED WRITE LOOP ] ----------------------------+
Write Chunk 1 -> OK?                                   |
       | YES                                           |
       v                                               |
Write Chunk 2 -> OK?                                   | (On ANY error)
       | YES                                           |
       v                                               |
Write Chunk N ...                                      |
       | YES                                           |
       v                                               v
[ PERSISTENT EVIDENCE ]                      [ HALT IMMEDIATELY ]
Record status to NVRAM / PARAM               Abort all future writes;
           |                                 Preserve failure diagnostic;
           v                                 Enter safe error loop
[ CONTROLLED RESET ]
Arm INFORM3 = 0x12345601 -> PMU Reset
```

1. **Fail-Closed Execution**:
   - Any non-zero return code from `blk_bwrite` immediately halts all subsequent writes.
   - The loop must break immediately (`cbnz w0, 2f`). No further chunks or partitions may be touched.
2. **Precondition Validation**:
   - The entire 38 MB bundle, table layout, chunk checksums, and partition capacities must be validated **in DRAM before any write instruction is issued**.
   - Verification must occur pre-flash using `payload_verifybundle.S`.
3. **Per-Write Verification**:
   - Because in-payload `blk_bread` crashes the block driver, verification must occur either:
     - Pre-flash in DRAM (confirming that staged source bytes match the signed bundle exactly), AND
     - Post-flash in a **separate, clean host-driven read session** (`payload_cmp3.bin` pattern).
4. **Persistent Evidence**:
   - Volatile DRAM (`0xE0002000`) does not reliably survive warm reboot.
   - The payloads now persist the completion code through **PARAM item `0x30`** via `param_set(0x30, status, save=1)` (`0xf485e5e0`) before reset. Item `0x30` is the durable slot proven in sections 12/18; `0x31..0x3f` re-default at boot and `0x40..0x49` are the kernel command line. The host reads item `0x30` back on the next Download Mode entry.
5. **Recovery Feasibility**:
   - An independent recovery plan must exist for every failure point before production execution.

---

## 6. Failure-Mode & Recovery Matrix

| Failure Mode | Point of Occurrence | Immediate Hardware Effect | Impact on Download Mode | Recovery Feasibility |
| :--- | :--- | :--- | :--- | :--- |
| **Early Write Abort** (`fld.bin` or `ldfw.img`) | First chunks of write phase | Primary bootloader or EL3 firmware corrupted on UFS | **FATAL**. BL1 signature check fails on reboot. Sboot never executes. | **None via USB**. Requires UFS ISP / JTAG reprogramming. |
| **Middle Write Abort** (`up_param`, `keystorage`, `harx`) | Intermediate chunks | Non-executable assets corrupted; `sboot.bin` untouched | **Recoverable**. Sboot executes, detects boot parameter error, re-enters Download Mode. | Re-enter Download Mode, re-flash missing partitions. |
| **Final Write Abort** (`sboot.bin`) | Final chunks | Bootloader code partially overwritten | **FATAL**. BL1 rejects damaged LK header. Download Mode lost. | **None via USB**. Requires UFS ISP / JTAG reprogramming. |
| **Premature Re-Signed BL Flash** | Re-signed `sboot.bin` flashed without KEY2 fuse | Custom-signed LK written to UFS while SoC has stock root key | **FATAL**. BL1 verifies against Samsung public root, rejects custom key, halts CPU. | **Permanent Brick**. Cannot be unlocked or recovered via USB. |
| **Driver Lockup / MMU-off Hang** | During `blk_bwrite` | UFS DMA controller stalls; CPU spins in payload | Unresponsive until hardware hard-reset (Power + Vol Down 7s) | Depends entirely on which partition was in-flight when driver hung. |

### Download Mode Re-Entry Flag (`INFORM3`) Reality:
Writing `0x12345601` to PMU `INFORM3` (`0x1186080c`) requests that the early boot sequence enter Download Mode instead of booting Android.
- **Critical Limitation**: BL1 must successfully load, authenticate, and execute `sboot.bin` for `INFORM3` to be evaluated.
- If `sboot.bin` or `fld.bin` is corrupted, **Download Mode is never reached**, regardless of what is in `INFORM3`.
- `INFORM3` is a restart hint, **not** a disaster recovery mechanism.

---

## 7. Static vs Hardware-Proven Boundaries

### Hardware-Proven:
1. **V3 Staging**: 38 MB staged contiguously at `0xC5300000` via two budget-compliant requests (`0x1AF0000` + `0xA10000`).
2. **Bundle Integrity**: All 74 chunks (38,797,312 bytes) verified byte-exact in DRAM using `payload_verifybundle.S`.
3. **Execution Primitive**: MMU-off EL1 execution achieved via `TX_TRAMPOLINE` context hijack at `0xE0001000`.
4. **Single Block Write**: Byte-exact `blk_bwrite` proven on non-critical test sectors (`0x1000`/`0x1008`).
5. **Single Block Read**: Byte-exact `blk_bread` proven across test sectors and partition headers.
6. **LUN 1 & LUN 4 Write Access**: read-identical-write probes on `FLD` and `LDFW` returned `bwrite` 0 with content byte-preserved (hashes match stock) — neither LU is hardware write-protected (section 45).
7. **Bulk Multi-Partition Write (38 MB / 46 chunks)**: the stock-set full flash completed across all 12 partitions, reset to Download Mode, and `FLD`/`LDFW`/`sboot` read back byte-identical to stock (section 45).

### Unproven (Static Analysis Only):
1. **UFS Block Driver Re-initialization**: Whether a controller soft-reset sequence can make `blk_bread` safe immediately after `blk_bwrite` without a full chip reboot.

### Result-Channel Note (correcting an earlier §12-based claim):
- `param_set(0x30, status, save=1)` from the **MMU-off** payload does **not** persist (item `0x30` stayed `0xdeadbeef` after a completed MMU-off run); only the MMU-on gadget path commits the flash save. The result channel in practice is the **DRAM mailbox at `0xE0002000`**, which is stable across payload warm resets (section 45).

---

## 8. Milestone Roadmap & Artifact Status Notice

### Strict Milestone Separation:
```
[ MILESTONE 1: Bundle & Key Validation ] -----------------------------> COMPLETE (Host-side)
  - Validate image SHA256 hashes, signatures, and PIT offsets

[ MILESTONE 2: Non-Destructive Staging & Verification ] ---------------> COMPLETE (Hardware-verified)
  - 38 MB two-request staging verified byte-exact in DRAM

[ MILESTONE 3: Flash-Path Correctness & Recovery Feasibility ] -------> COMPLETE (Hardware-verified, section 45)
  - Read-identical-write probes on LUN 1 (FLD) and LUN 4 (LDFW) passed (write accepted, content preserved)
  - Stock-set full flash (46 chunks, content-identical) completed and read back byte-identical
  - Fail-closed abort logic verified by static disassembly + unit tests (never tripped on device)
  - Result channel: DRAM mailbox 0xE0002000 (param_set from MMU-off does not persist)

[ MILESTONE 4: Trust-Chain Transition (KEY2 Fuse) ] ------------------> STRICTLY GATED / UNTOUCHED
  - Irreversible OTP operation
  - NEVER executed as part of staging or flash testing
```

### Artifact Status Notice:
- The legacy hazards described in this document (hardcoded `0xC6000000` verify buffer, no abort on write failure, unconditional reset) applied to the pre-`2f33232` `payload_multiflash.S`. That revision has since been fixed: the verify buffer now comes from table header `+0x00` (default `0` disables readback), the first failed `blk_bwrite` aborts the loop, `sboot.bin` is written last, and `INFORM3` is armed before reset.
- `payload_multiflash.S` is therefore **not frozen**; the current file is the corrected version. Any future change must preserve those four properties.
- The legacy defect description remains in sections 2 and 4 as historical evidence of what was wrong and why.
- Production flashing remains strictly blocked (**NO-GO**) until Milestone 3 passes completely on non-critical test sectors.
