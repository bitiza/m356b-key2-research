# Samsung M35 Pre-Flash Architecture & Evidence Audit

**Target**: Samsung Galaxy M35 5G (`SM-M356B`), Exynos 1380 (`s5e8835`), firmware `M356BXXU8DZE3` (`sboot.bin` file offset `0xf1000`, VA base `0xf4800000`).  
**Audited HEAD**: `1d33b1e` (verified clean working tree ahead of `origin/master` `2f33232`).  
**Operational Scope**: Pure read-only static analysis and architecture audit. No hardware writes, no flashing, no payload execution, no PARAM modification, and no KEY2/OTP operations.

---

## 1. Executive Summary & Flash-Readiness Status

Following the empirical staging of the 38.74 MB re-signed bootloader bundle and the formal closure of the scratch-partition qualification, this audit establishes the low-level architectural, mathematical, and operational constraints governing the M35 flash pipeline.

### Flash-Readiness Decision Matrix

| Domain | Status | Operational Verdict |
| :--- | :---: | :--- |
| **Bundle Construction & Signing Validation** | **Complete** | 12 DZE3 images extracted, patched, re-signed, and verified byte-exact. |
| **DRAM Staging & Pre-Reset Verification** | **Complete** | Two-request matched stream (`0x1AF0000` + `0xA10000` = `0x2500000`) verified byte-exact in RAM. |
| **Scratch Partition Qualification** | **Closed (No Target)** | Formally closed. Zero unallocated extents $\ge 38\text{ MB}$; existing partitions (`DQMDBG`, `USERDATA`, `BOTA`, `KEYREFUGE`) carry catastrophic brick hazards. |
| **Cross-LUN Write Qualification** | **Unvalidated** | Sustained multi-chunk write never executed on hardware; LUN 1 and LUN 4 hardware write-protection attributes unproven. |
| **Production Partition Flashing** | **NO-GO** | **BLOCKED**. Inadequate post-reset evidence persistence and lack of independent early-boot recovery. |
| **KEY2 OTP Fuse Modification** | **PROHIBITED** | **STRICTLY PROHIBITED**. Irreversible hardware operation gated on production flash validation. |

---

## 2. Static Payload Architecture Review

The repository provides two table-driven flash payloads in `tools/payloads/`:
- `payload_writeonly.S`: Dedicated write-only flasher that completely bypasses read-back.
- `payload_multiflash.S`: Dual-phase flasher with an opt-in verify phase (`Phase 2`), gated by the host.

### Table Format at `0xC5200000`
Both payloads consume a binary descriptor table staged at `0xC5200000`:
- `+0x00` (`u64`): Verify buffer base address. If `0`, Phase 2 readback is skipped.
- `+0x08` (`u32`): Chunk entry count $N$ (for the 12-image bundle, $N = 46$).
- `+0x0C` (`u32`): Reserved / padding.
- `+0x10` ($N \times 32$ bytes): Array of chunk descriptors:
  - `+0x00` (`u64`): Source address in DRAM (`0xC5300000 .. 0xC77F2600`).
  - `+0x08` (`u32`): Target starting sector (512-byte logical block address).
  - `+0x0C` (`u32`): Transfer length in bytes (sector-aligned, $\le \text{0xFF000}$).
  - `+0x10` (`u32`): Target UFS Logical Unit Number (`lun`: 0, 1, or 4).
  - `+0x14` (`u32`): Reserved padding.

### Operational Review & Hazards Resolved

```
+---------------------------------------------------------------------------------------+
| PAYLOAD CONTROL FLOW                                                                  |
+---------------------------------------------------------------------------------------+
|  _start:                                                                              |
|    Clear DRAM status mailbox at 0xE0002000 (0xe0002000 = 0, 0xe0002004 = 0)           |
|    Load descriptor table base (0xC5200000), read count w20, point x21 to entry 0      |
|                                                                                       |
|  [Phase 1: Write Loop]                                                                |
|  1: ldr x0,  [x21]       ; Source buffer in DRAM                                      |
|     ldr w1,  [x21, #16]  ; LUN (0, 1, or 4)                                           |
|     ldr w2,  [x21, #8]   ; Start sector (512B)                                        |
|     ldr w3,  [x21, #12]  ; Byte count (<= 0xFF000)                                    |
|     blr blk_bwrite       ; Call 0xf48474f0                                            |
|     orr [0xE0002000], w0 ; Accumulate error code                                      |
|     cbnz w0, 2f          ; ABORT ON FIRST FAILED WRITE (Safety Halt)                  |
|     add x21, x21, #32    ; Next descriptor                                            |
|     sub w20, w20, #1     ; Decrement count                                            |
|     b.ne 1b                                                                           |
|                                                                                       |
|  2: [Write Abort / Exit Path]                                                         |
|     If [0xE0002000] == 0: 0xE0002004 = 0x600d (SUCCESS)                               |
|     If [0xE0002000] != 0: 0xE0002004 = 0xdead (FAILURE)                               |
|                                                                                       |
|  [Phase 2: Verification (payload_multiflash.S only)]                                  |
|     Skipped if w23 != 0 (write error) OR x22 == 0 (verify buffer NULL).               |
|     If enabled: blk_bread into verify buffer, qword compare with staged source.       |
|                                                                                       |
|  [Reset Trigger]                                                                      |
|     Arm PMU_INFORM3 (0x1186080c) = 0x12345601 (Request Download Mode)                 |
|     Trigger PMU SWRESET: [0x11863c00] |= 2                                            |
|     Loop indefinitely (b .) until hardware resets SoC                                 |
+---------------------------------------------------------------------------------------+
```

1. **Abort on First Failure**:
   Both payloads execute `cbnz w0, 2f` immediately following `blr blk_bwrite`. If any single chunk write returns a non-zero status code, the loop terminates immediately. Remaining chunks are skipped, preventing cascading corruption across partition boundaries.
2. **Elimination of Verify Buffer Collision**:
   In older revisions, `payload_multiflash.S` hardcoded the verify buffer at `0xC6000000`. Staging the 38.74 MB bundle spans `0xC5300000 .. 0xC77F2600`, placing `0xC6000000` directly inside `up_param.bin` / `harx.bin` source data. Readback into `0xC6000000` clobbered staged source bytes, rendering verification invalid. Commit `2f33232` eliminated this hazard:
   - Verification is now opt-in via table header `+0x00`.
   - When enabled via `multi_flash(verify=True)`, the host dynamically positions the verify buffer at `(bundle_end + 0xFFF) & ~0xFFF` (`0xC7800000`), completely clear of the staged payload.
3. **Phase 2 Readback Default Disabled**:
   As documented in `KEY2_FUSE_ANALYSIS.md` §21, issuing `blk_bread` immediately following `blk_bwrite` in MMU-off EL1 crashes the UFS block driver host controller ring. `payload_writeonly.S` completely omits Phase 2, and `payload_multiflash.S` defaults header `+0x00` to 0, leaving Phase 2 inactive.

---

## 3. Low-Level Write Call Chain & Driver Dispatch

Static disassembly of `sboot.bin` establishes the complete, un-virtualized call graph from payload entry down to hardware SCSI Command Descriptor Block (CDB) submission.

```
========================================================================================
COMPLETE WRITE DISPATCH CALL GRAPH:
========================================================================================
payload loop (tools/payloads/payload_writeonly.S:37)
  |
  +--> blr x16  [x16 = 0xf48474f0: blk_bwrite]
         |
         | Arguments: x0 = source DRAM addr, w1 = LUN, w2 = sector, w3 = byte count
         |
         +--> 0xf484750c: cbz w3, #0xf4847558  ; Check count != 0 (returns -1 if zero)
         +--> 0xf4847514: mov w0, w2           ; Pass LUN in w0
         +--> 0xf484751c: bl 0xf4847164        ; bdev_get(lun)
         |      |
         |      +--> 0xf4847180: ldr w8, [0xf4c745f8]  ; Read bMode (1 = SCSI/UFS, 2 = eMMC)
         |      +--> 0xf48471ac: adrp x1, "scsi"       ; Format string "scsi" + lun
         |      +--> 0xf48471c0: add w8, lun, #'0'     ; ASCII digit ('0', '1', '4')
         |      +--> 0xf48471c4: strb w8, [sp, #4]     ; Stack buffer = "scsi0\0", etc.
         |      +--> 0xf4847224: bl 0xf490c11c         ; bio_open(sp)
         |             +--> Searches registered bdev linked list at 0xf49e5908
         |             +--> Increments bdev->refcount ([x0, #0x10])
         |             +--> Returns pointer to struct bdev in x0
         |
         +--> 0xf4847520: cbz x0, #0xf4847570  ; If bdev == NULL -> print error, return -1
         +--> 0xf4847524: ldr x8, [x0, #0xb0]  ; Load bdev->write method pointer
         +--> 0xf484752c: cbz x8, #0xf4847588  ; If write == NULL -> close bdev, return -1
         +--> 0xf4847540: blr x8               ; Invoke bdev->write (generic_bdev_write)
                |
                | Target: 0xf490d7ec [generic_bdev_write]
                | Arguments: x0 = bdev, x1 = buf, w2 = sector, w3 = byte count
                |
                +--> 0xf490d81c: sub w8, w3, #1
                +--> 0xf490d820: lsr w27, w8, #9       ; w27 = (count - 1) >> 9
                +--> 0xf490d848: add w11, w27, #1      ; w11 = sector_count = ceil(count / 512)
                +--> 0xf490d900: cbnz w8, #0xf490d910  ; Check sector alignment (w8 = sector % 8)
                |
                +--> [Aligned Direct Path]:
                |      +--> 0xf490d988: blr x8         ; bdev->driver_write (0xf4833a7c)
                |             |
                |             +--> 0xf4833a7c: [scsi_write_10]
                |                    +--> Builds 10-byte SCSI Command Descriptor Block:
                |                    |      CDB[0]   = 0x2A (WRITE_10)
                |                    |      CDB[1]   = 0x00
                |                    |      CDB[2..5]= LBA (Big-Endian 32-bit sector)
                |                    |      CDB[7..8]= Sector count (Big-Endian 16-bit)
                |                    +--> DMA transfer length: sectors * 512 bytes
                |                    +--> Dispatches to UFS Host Controller DMA ring
                |                    +--> Returns w0 = 0 (Success) or error status
                |
                +--> [Unaligned RMW Path] (Bypassed by host 512-byte padding):
                |      +--> Reads whole sector into stack buffer via scsi_read_10 (0xf48338e0)
                |      +--> Merges unaligned slice via memcpy (0xf485b81c)
                |      +--> Writes sector back via scsi_write_10 (0xf4833a7c)
                |
                +--> 0xf490dc0c: mov w0, wzr           ; Returns 0 on successful write
                +--> 0xf490d9c4: mov w0, #-1           ; Returns -1 on write failure
         |
         +--> 0xf4847548: mov x0, x19                  ; Pass bdev pointer
         +--> 0xf484754c: bl 0xf490c1a8                ; bio_close(bdev)
         +--> 0xf4847550: mov w0, w20                  ; Return write status (0 = OK, -1 = ERR)
         +--> 0xf48475b8: ret
```

### Calling Convention & Register Semantics
- **`x0` (Source DRAM Address)**: Physical address of chunk data in DRAM (`0xC5300000 .. 0xC77F2600`).
- **`w1` (UFS LUN)**: Target SCSI Logical Unit Number:
  - `0`: LUN 0 (`scsi0`) — General storage partitions (`BOOTLOADER`, `HARX`, etc.).
  - `1`: LUN 1 (`scsi1`) — Boot LU 1 (`FLD`).
  - `4`: LUN 4 (`scsi4`) — Protected firmware LU (`LDFW`, `TZSW`, `TZAR`, `SSP`).
- **`w2` (Sector Offset)**: 512-byte Logical Block Address (derived from PIT `block_start * 8`).
- **`w3` (Byte Count)**: Total chunk size in bytes (always a multiple of 512, maximum `0xFF000`).

---

## 4. Mathematical Verification of the 46-Entry Flash Table

The flash descriptor table constructed by `build_flash_table()` partitions the 12 re-signed images into **46 discrete chunk entries**. Every entry was verified against `work/device.pit` (`0x12349876`, 49 partitions) and the DZE3 image specifications.

### Summary Metrics
- **Total Bundle Raw Size**: 38,740,824 bytes (`0x024F2358`, ~36.9461 MiB).
- **Total Sector-Padded Size**: **38,741,504 bytes** (`0x024F2600`, ~36.9468 MiB).
- **Total Chunks**: **46 entries** (each $\le \text{0xFF000}$ bytes, multiple of 512).
- **DRAM Staged Span**: `0xC5300000 .. 0xC77F2600` (zero gaps, zero overlaps).
- **Descriptor Table Span**: `0xC5200000 .. 0xC52005D0` (terminates 1,047,088 bytes prior to staged data).
- **Dynamic Verify Buffer**: `0xC7800000` (placed at `0xC77F3000` / `0xC7800000`, completely clear of staged data).

### Comprehensive 46-Chunk Descriptor Table

| Chunk # | Image Name | LUN | DRAM Source | Sector Range (512B) | Chunk Size (Bytes) | Partition Name | Capacity Margin |
|:---:|:---|:---:|:---:|:---:|:---:|:---|:---:|
| **00** | `fld.bin` | 1 | `0xC5300000` | `0x000000 .. 0x0007F8` | `0x0FF000` (1,044,480 B) | `FLD` | — |
| **01** | `fld.bin` | 1 | `0xC53FF000` | `0x0007F8 .. 0x000FF0` | `0x0FF000` (1,044,480 B) | `FLD` | — |
| **02** | `fld.bin` | 1 | `0xC54FE000` | `0x000FF0 .. 0x0017E8` | `0x0FF000` (1,044,480 B) | `FLD` | — |
| **03** | `fld.bin` | 1 | `0xC55FD000` | `0x0017E8 .. 0x001FE0` | `0x0FF000` (1,044,480 B) | `FLD` | — |
| **04** | `fld.bin` | 1 | `0xC56FC000` | `0x001FE0 .. 0x002000` | `0x004000` (16,384 B) | `FLD` | **0 B** (Exact) |
| **05** | `up_param.bin` | 0 | `0xC5F00000` | `0x01C000 .. 0x01C7F8` | `0x0FF000` (1,044,480 B) | `UP_PARAM` | — |
| **06** | `up_param.bin` | 0 | `0xC5FFF000` | `0x01C7F8 .. 0x01CFF0` | `0x0FF000` (1,044,480 B) | `UP_PARAM` | — |
| **07** | `up_param.bin` | 0 | `0xC60FE000` | `0x01CFF0 .. 0x01D75E` | `0x0EDC00` (973,824 B) | `UP_PARAM` | **+5,201.0 KiB** |
| **08** | `keystorage.bin`| 0 | `0xC61EBC00` | `0x020000 .. 0x020400` | `0x080000` (524,288 B) | `KEYSTORAGE` | **0 B** (Exact) |
| **09** | `harx.bin` | 0 | `0xC626BC00` | `0x03C400 .. 0x03CBF8` | `0x0FF000` (1,044,480 B) | `HARX` | — |
| **10** | `harx.bin` | 0 | `0xC636AC00` | `0x03CBF8 .. 0x03D3F0` | `0x0FF000` (1,044,480 B) | `HARX` | — |
| **11** | `harx.bin` | 0 | `0xC6469C00` | `0x03D3F0 .. 0x03DBE8` | `0x0FF000` (1,044,480 B) | `HARX` | — |
| **12** | `harx.bin` | 0 | `0xC6568C00` | `0x03DBE8 .. 0x03DC00` | `0x003000` (12,288 B) | `HARX` | **0 B** (Exact) |
| **13** | `dtp.bin` | 0 | `0xC656BC00` | `0x03DC00 .. 0x03E3F8` | `0x0FF000` (1,044,480 B) | `DRM_PLUGIN` | — |
| **14** | `dtp.bin` | 0 | `0xC666AC00` | `0x03E3F8 .. 0x03EBF0` | `0x0FF000` (1,044,480 B) | `DRM_PLUGIN` | — |
| **15** | `dtp.bin` | 0 | `0xC6769C00` | `0x03EBF0 .. 0x03EC00` | `0x002000` (8,192 B) | `DRM_PLUGIN` | **+1,024.0 KiB** |
| **16** | `uh.bin` | 0 | `0xC676BC00` | `0x03F400 .. 0x03F63F` | `0x047E00` (294,400 B) | `UH` | **+1,760.5 KiB** |
| **17** | `vbmeta.img` | 0 | `0xC67B3A00` | `0x0FD480 .. 0x0FD494` | `0x002800` (10,240 B) | `VBMETA` | **+54.0 KiB** |
| **18** | `ldfw.img` | 4 | `0xC67B6200` | `0x000000 .. 0x0007F8` | `0x0FF000` (1,044,480 B) | `LDFW` | — |
| **19** | `ldfw.img` | 4 | `0xC68B5200` | `0x0007F8 .. 0x000FF0` | `0x0FF000` (1,044,480 B) | `LDFW` | — |
| **20** | `ldfw.img` | 4 | `0xC69B4200` | `0x000FF0 .. 0x0017E8` | `0x0FF000` (1,044,480 B) | `LDFW` | — |
| **21** | `ldfw.img` | 4 | `0xC6AB3200` | `0x0017E8 .. 0x001FE0` | `0x0FF000` (1,044,480 B) | `LDFW` | — |
| **22** | `ldfw.img` | 4 | `0xC6BB2200` | `0x001FE0 .. 0x0027D8` | `0x0FF000` (1,044,480 B) | `LDFW` | — |
| **23** | `ldfw.img` | 4 | `0xC6CB1200` | `0x0027D8 .. 0x002FD0` | `0x0FF000` (1,044,480 B) | `LDFW` | — |
| **24** | `ldfw.img` | 4 | `0xC6DB0200` | `0x002FD0 .. 0x0037C8` | `0x0FF000` (1,044,480 B) | `LDFW` | — |
| **25** | `ldfw.img` | 4 | `0xC6EAF200` | `0x0037C8 .. 0x003FC0` | `0x0FF000` (1,044,480 B) | `LDFW` | — |
| **26** | `ldfw.img` | 4 | `0xC6FAE200` | `0x003FC0 .. 0x004000` | `0x008000` (32,768 B) | `LDFW` | **0 B** (Exact) |
| **27** | `tzsw.img` | 4 | `0xC6FB6200` | `0x004000 .. 0x0047F8` | `0x0FF000` (1,044,480 B) | `TZSW` | — |
| **28** | `tzsw.img` | 4 | `0xC70B5200` | `0x0047F8 .. 0x004FF0` | `0x0FF000` (1,044,480 B) | `TZSW` | — |
| **29** | `tzsw.img` | 4 | `0xC71B4200` | `0x004FF0 .. 0x005000` | `0x002000` (8,192 B) | `TZSW` | **0 B** (Exact) |
| **30** | `tzar.img` | 4 | `0xC71B6200` | `0x005000 .. 0x0057F8` | `0x0FF000` (1,044,480 B) | `TZAR` | — |
| **31** | `tzar.img` | 4 | `0xC72B5200` | `0x0057F8 .. 0x005FF0` | `0x0FF000` (1,044,480 B) | `TZAR` | — |
| **32** | `tzar.img` | 4 | `0xC73B4200` | `0x005FF0 .. 0x0067E8` | `0x0FF000` (1,044,480 B) | `TZAR` | — |
| **33** | `tzar.img` | 4 | `0xC74B3200` | `0x0067E8 .. 0x006FE0` | `0x0FF000` (1,044,480 B) | `TZAR` | — |
| **34** | `tzar.img` | 4 | `0xC75B2200` | `0x006FE0 .. 0x0077D8` | `0x0FF000` (1,044,480 B) | `TZAR` | — |
| **35** | `tzar.img` | 4 | `0xC76B1200` | `0x0077D8 .. 0x007C02` | `0x085400` (545,792 B) | `TZAR` | **+511.0 KiB** |
| **36** | `ssp.img` | 4 | `0xC7736600` | `0x008000 .. 0x0085E0` | `0x0BC000` (770,048 B) | `SSP` | **+272.0 KiB** |
| **37** | `sboot.bin` | 0 | `0xC5700000` | `0x014000 .. 0x0147F8` | `0x0FF000` (1,044,480 B) | `BOOTLOADER` | — |
| **38** | `sboot.bin` | 0 | `0xC57FF000` | `0x0147F8 .. 0x014FF0` | `0x0FF000` (1,044,480 B) | `BOOTLOADER` | — |
| **39** | `sboot.bin` | 0 | `0xC58FE000` | `0x014FF0 .. 0x0157E8` | `0x0FF000` (1,044,480 B) | `BOOTLOADER` | — |
| **40** | `sboot.bin` | 0 | `0xC59FD000` | `0x0157E8 .. 0x015FE0` | `0x0FF000` (1,044,480 B) | `BOOTLOADER` | — |
| **41** | `sboot.bin` | 0 | `0xC5AFC000` | `0x015FE0 .. 0x0167D8` | `0x0FF000` (1,044,480 B) | `BOOTLOADER` | — |
| **42** | `sboot.bin` | 0 | `0xC5BFB000` | `0x0167D8 .. 0x016FD0` | `0x0FF000` (1,044,480 B) | `BOOTLOADER` | — |
| **43** | `sboot.bin` | 0 | `0xC5CFA000` | `0x016FD0 .. 0x0177C8` | `0x0FF000` (1,044,480 B) | `BOOTLOADER` | — |
| **44** | `sboot.bin` | 0 | `0xC5DF9000` | `0x0177C8 .. 0x017FC0` | `0x0FF000` (1,044,480 B) | `BOOTLOADER` | — |
| **45** | `sboot.bin` | 0 | `0xC5EF8000` | `0x017FC0 .. 0x018000` | `0x008000` (32,768 B) | `BOOTLOADER` | **0 B** (Exact) |

### LUN Chunk Allocation Reconciliation
An apparent discrepancy exists across project discussions regarding chunk distribution across LUNs:
- Earlier report: *LUN 1 (5 chunks), LUN 4 (23 chunks), LUN 0 (18 chunks)* (sum = 46).
- True hardware table: *LUN 1 (5 chunks), LUN 4 (19 chunks), LUN 0 (22 chunks)* (sum = 46).

**Reconciliation**:
`harx.bin` consists of exactly 4 chunks (`0x300000` bytes: $3 \times \text{0xFF000} + \text{0x3000}$). Because HARX represents Hardware Root of Trust / Knox security firmware, earlier reviewers intuitively grouped it under LUN 4 alongside other security images (`ldfw`, `tzsw`, `tzar`, `ssp`), calculating $19 + 4 = 23$ chunks for LUN 4 and $22 - 4 = 18$ chunks for LUN 0.  
However, `work/device.pit` entry 9 explicitly assigns `HARX` to **LUN 0** (`0x007880` 4KB blocks = sector `0x03C400`). The actual generated table adheres strictly to `device.pit`: LUN 0 contains 22 chunks (13 non-sboot + 9 sboot), LUN 4 contains 19 chunks, and LUN 1 contains 5 chunks.

### Write-Order Prioritization
`build_flash_table()` applies a stable sort:
```python
entries.sort(key=lambda e: 1 if os.path.basename(e[4]) == "sboot.bin" else 0)
```
Chunks 00 through 36 write all non-bootloader partitions across LUN 1, LUN 0, and LUN 4. `sboot.bin` (chunks 37 through 45) is written strictly **last**. If any preceding chunk write fails, the payload immediately aborts without touching the active LK binary on LUN 0.

---

## 5. Comprehensive Audit of Reset Paths & Evidence Persistence

A fundamental requirement for flashing production firmware is that completion and failure states must be reliably reported to the host. We audit all known device reset paths on the M35:

```
+----------------------------------------------------------------------------------------------------+
| AUDITED RESET PATHS & POST-RESET SURVIVAL                                                          |
+----------------------------------------------------------------------------------------------------+
| 1. PMU Software Reset (0x11863c00 |= 2)                                                            |
|    - Used by payload_writeonly.S and payload_multiflash.S.                                         |
|    - Asserts full SoC reset lines. BL0 and BL1 execute.                                            |
|    - DDR PHY timings re-trained; DRAM mailbox at 0xE0002000 is corrupted / zeroed.                |
|    - INFORM3 (0x1186080c) survives (always-on PMU domain).                                         |
|    - Host USB session terminated abruptly without reading mailbox.                                 |
|                                                                                                    |
| 2. Odin Opcode 0x67 Subcommand 1 (ODIN_RESET)                                                      |
|    - Handler 0xf48bb690 -> 0xf48bbb5c -> calls _sys_restart('N', "ODIN_RESET", "null").             |
|    - Does NOT memset DRAM staging buffers (unlike subcommand 0 which wipes 0xce800000/0xc5000000).  |
|    - Does NOT arm INFORM3 (string "ODIN_RESET" != "download"). Reboots to normal Android!          |
|    - Invokes 0xf481d4dc which writes 2 to 0x11863c00 (same PMU SWRESET). DRAM lost.                |
|                                                                                                    |
| 3. PSCI / SMC SYSTEM_RESET (0x84000009)                                                            |
|    - Secure monitor reset via EL3 ATF monitor call.                                                |
|    - Cold/warm reboot; DRAM reinitialized; zero host-attributable evidence preserved.              |
|                                                                                                    |
| 4. Hardware Watchdog Timer (WDT) Reset                                                             |
|    - Trips if CPU hangs, bus wedges, or MMU-off readback stalls the UFS controller.                |
|    - Hard reset. PMU resets SoC. All volatile DRAM state destroyed.                                |
+----------------------------------------------------------------------------------------------------+
```

### The Host-Side False-Positive Flaw
In `tools/m35_exec.py` (`multi_flash`, lines 836–847):
```python
time.sleep(2)
try:
    self.cmd(101, 9, timeout=5000)
except (usb.core.USBError, RuntimeError):
    pass
time.sleep(12)
try:
    self.cmd(100, 0, timeout=5000)
    print("[multi] device still answering -> chain did not take")
    return 1
except (usb.core.USBError, RuntimeError):
    print("[multi] device reset -> flash payload executed")
    return 0
```
This logic creates a critical false-positive vulnerability:
1. The host script assumes that if `cmd(100, 0)` raises `USBError` (device disconnected), the flash payload executed successfully and returns `0`.
2. However, a USB disconnection occurs identically under all of the following conditions:
   - The payload executed and flashed all 46 chunks successfully.
   - The payload faulted immediately at instruction 0 (`0xE0001000`) and the SoC panicked.
   - The first write to LUN 1 failed, wrote `0xdead` to volatile DRAM, and immediately triggered PMU reset.
   - The UFS block driver hung on chunk 3 and the hardware watchdog timer rebooted the device 10 seconds later.
3. Because the DRAM mailbox (`0xE0002000`) does not survive the DDR PHY reset, the host **cannot read back the status word after reset**. The host script is completely blind to whether the flash succeeded, partially failed, or crashed.

### PARAM Telemetry Channel vs Volatile DRAM
While volatile DRAM at `0xE0002000` is corrupted upon PMU reset, hardware experiments in §12 and §18 established that `param_set(0x30, status, 0, 1)` at `0xf485e5e0` can successfully store status into non-volatile PARAM item 0x30.
- `payload_multiflash.S` includes an implementation persisting `w1 = [0xE0002020]` to item `0x30` via `0xf485e5e0`.
- However, `payload_writeonly.S` currently omits `param_set`, and host script `tools/m35_exec.py` never reads back item `0x30` via `cmd(105)` (`process_rqt_devinfo`) after reset.
- As a result, the runner pipeline remains uninstrumented: the host cannot confirm whether writes succeeded without host-side PARAM readback integration.

### The Limits of `INFORM3`
Writing `0x12345601` to `PMU_INFORM3` (`0x1186080c`) instructs BL1 to re-enter Download Mode upon reboot. However:
- `INFORM3` is a **cooperative request mechanism** for an intact firmware chain.
- BL1 only honors `INFORM3` after verifying and executing BL2 / LK (`sboot.bin`).
- If `sboot.bin` or `fld.bin` is corrupted or partially written, BL1 verification fails. The device halts in an unrecoverable crash or emergency download state. `INFORM3` provides **zero fault-recovery capability** for broken bootloaders.

---

## 6. Epistemological Evidence Matrix

To maintain strict scientific and security rigor, all findings in this investigation are categorized into empirical observations, synthetic verifications, and static inferences.

| Claim / Observation | Classification | Supporting Evidence | Operational Implication |
| :--- | :---: | :--- | :--- |
| **Odin Protocol USB Framing & Session Dispatch** | **Hardware-Confirmed** | Verified on device: `cmd(100)`, `cmd(101)` handshake, packet replies. | Reliable command transport. |
| **38.74 MB Two-Request Staging (`0x2500000`)** | **Hardware-Confirmed** | Empirical staging via matched stream (`0x1AF0000` + `0xA10000`) verified byte-exact. | Bundle fits completely in RAM without staging errors. |
| **PMU SWRESET Register Mechanics (`0x11863c00 |= 2`)** | **Hardware-Confirmed** | Writing bit 1 triggers instantaneous hardware AP reboot on device. | Reliable hardware reboot mechanism. |
| **DRAM Mailbox Loss Across Hardware Reset** | **Hardware-Confirmed** | DDR PHY retraining destroys un-refreshed memory; readback of post-reset markers unviable. | Status word at `0xE0002000` is non-persistent. |
| **MMU-Off Read-After-Write Driver Crash** | **Hardware-Confirmed** | Empirical test in §21 showed immediate driver stall on `blk_bread` after `blk_bwrite`. | In-payload verify phase must remain disabled. |
| **46-Chunk Table Arithmetic & Bounds** | **Host-Validated** | 64 unit tests via `python3 -m unittest discover -s tools -p 'test_*.py'`; mathematical proof of zero gaps and bounds compliance. | Table descriptors mathematically correct. |
| **Verify Buffer Offset Calculation** | **Host-Validated** | Synthetic test proves dynamic buffer at `0xC7800000` avoids staged bundle collision. | Legacy `0xC6000000` overwrite eliminated. |
| **Write Dispatch Call Tree (`blk_bwrite` $\to$ SCSI)** | **Static Disassembly** | Capstone disassembly of `0xf48474f0`, `0xf4847164`, `0xf490d7ec`, `0xf4833a7c`. | Calling convention and argument units verified. |
| **Opcode `0x67 sub 1` Calling `_sys_restart`** | **Static Disassembly** | Disassembly of `0xf48bb690` showing branch to `0xf48bbb5c`, zero memset, no INFORM3 arming. | `0x67 sub 1` is normal reboot, not Download Mode reboot. |
| **BOTA Partition Bootloader Update Trigger** | **Static Inference** | Disassembly of `0xf494ae58` checking sboot magic header in BOTA partition. | Writing to BOTA risks triggering uncontrolled BL update. |
| **Cryptographic Footer & FBE Invalidation in `USERDATA`** | **Static Inference** | Inferred from Android/Samsung FBE encryption architecture and PIT metadata layout. | Scratch writes to USERDATA destroy user encryption keys. |
| **Hardware Write Protection on LUN 1 / LUN 4** | **Static Inference** | Inferred from standard UFS LU descriptors (`bLUWriteProtect`); untested in Download Mode. | Writes to LUN 1 / LUN 4 may fault at the SCSI controller level. |

---

## 7. Three Mandatory Flash-Readiness Criteria

Before any write operation to production partitions is permitted, the following three criteria must be satisfied:

### 1. Persistent Evidence Criterion
- **Requirement**: Execution completion and failure records must survive device reset and be independently readable by the host.
- **Deficiency**: The current pipeline relies on volatile DRAM at `0xE0002000`, which is wiped by DDR PHY calibration upon PMU reset. Host-side USB disconnect detection cannot distinguish success from panic, early abort, or watchdog reset.
- **Resolution Path**: Implement pre-reset status readout over USB (e.g. host polling completion before issuing reboot) or record status in non-volatile registers/extents that survive BL1 warm boot.

### 2. Per-LUN Qualification Criterion
- **Requirement**: LUN 0, LUN 1, and LUN 4 must be qualified as separate hardware write domains.
- **Deficiency**: Testing block writes on LUN 0 provides zero qualification for LUN 1 (`FLD`, Boot LU 1) or LUN 4 (`LDFW`, `TZSW`, `TZAR`, `SSP`, Protected Firmware LU). UFS logical units can have independent hardware write protection attributes (`bLUWriteProtect`) enabled by Samsung at the factory.
- **Resolution Path**: Validate that LUN 1 and LUN 4 accept SCSI `WRITE_10` commands in Download Mode without controller-level write-protection faults.

### 3. Independent Recovery Feasibility Criterion
- **Requirement**: A demonstrated, independent recovery mechanism must exist before any operation affecting early boot is initiated.
- **Deficiency**: `PMU_INFORM3` (`0x12345601`) is a software request flag inspected by BL1 and LK. If `sboot.bin` or `fld.bin` is damaged, BL1 signature verification fails, and Download Mode is unreachable.
- **Resolution Path**: Establish an independent recovery vector (e.g., Exynos 1380 USB Boot ROM emergency download mode via hardware test point / force-download strapping) capable of recovering a blank or corrupted UFS device.

---

## 8. Final Project Direction & Operational Directives

1. **Scratch Target Search**: **Formally Closed**. No disposable scratch extent exists on the DZE3 partition table.
2. **Production Flashing Gate**: **NO-GO**. Production flashing remains strictly blocked until the Persistent Evidence, Per-LUN Qualification, and Independent Recovery criteria are met.
3. **KEY2 OTP Fuse Gate**: **STRICTLY PROHIBITED**. Under no circumstances may any OTP burning operation be attempted.
4. **Immediate Next Step**: Shift research focus to designing a pre-reset host communication channel to capture byte-exact write execution logs over USB prior to initiating any reset.
