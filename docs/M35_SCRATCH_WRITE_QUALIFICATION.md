# M35 Scratch-Write Qualification & Feasibility Assessment

**Device**: Samsung Galaxy M35 5G (`SM-M356B`), Exynos 1380 (`s5e8835`), Firmware `M356BXXU8DZE3` (`sboot.bin` LK base `0xf4800000`).  
**Repository Revision**: `2f33232` (origin/master).  
**Investigation Mode**: Strictly Read-Only / Static Analysis. No device writes, no payload executions, no PARAM changes, no OTP/fuse operations.

---

## 1. Executive Summary & Qualification Verdict

This investigation evaluates whether the SM-M356B DZE3 device possesses a genuinely disposable UFS scratch region suitable for safely validating sustained multi-chunk block-write operations (~38.74 MB) prior to any production bootloader write.

### Qualification Verdict:
* **`DQMDBG`**: **HARD NO-GO**. Capacity is only **16.00 MiB**. Staging a 38.74 MB bundle into `DQMDBG` results in a **22.74 MiB overflow** directly into `VBMETA` (`0x0fd480`), `VBMETA_SYSTEM`, and `METADATA`, causing an immediate, fatal brick.
* **`USERDATA`**: **NO-GO**. Overwriting the start of `USERDATA` destroys the File-Based Encryption (FBE) superblocks, ext4/f2fs headers, and the Samsung cryptographic footer validated by `sboot.bin` (`0xf49650d4`), forcing a factory reset wipe or bricking Android boot.
* **`BOTA`**: **HARD NO-GO**. Capacity is 56.00 MiB, but `sboot.bin` contains BOTA update-status strings and BOTA/PIT handling (`0xf494ae58`, `0xf494833e`, `0xf4969553`), so it is a live bootloader-update staging container. Overwriting it risks triggering update evaluation on reboot.
* **`KEYREFUGE`**: **HARD NO-GO**. Samsung Knox Vault / TEE hardware-backed keystore refuge; overwriting risks permanent invalidation of Knox cryptographic state.
* **`DEBUG` & `CACHE`**: **NO-GO as a 38 MB scratch run**, but not because they are bricks. Both are recoverable reformat targets: `DEBUG` is kernel ramdump space and `CACHE` is recreated by recovery, so corrupting them costs diagnostics/cache, not recovery. They are rejected here because they live on **LUN 0** and therefore exercise none of the **LUN 1 (`FLD`)** or **LUN 4 (`LDFW`, `TZSW`)** write paths.
* **Overall Recommendation**: **NO-GO for Production Flashing**. There is no zero-risk, disposable 38 MB scratch target on this device that validates the multi-LUN bootloader write path.

---

## 2. DZE3 PIT Boundary Audit & Candidate Comparison

Inspection of the physical DZE3 partition table (`work/device.pit`, 49 partitions, header magic `0x12349876`):

### Candidate Partition Comparison Matrix:
| Partition Name | Idx | LUN | Start Sector (`512B`) | End Sector (`512B`) | Capacity (`MiB`) | 38MB Fits? | Apparent Subsystem Purpose | Data-Preservation Risk | Qualification Verdict |
|:---|:---:|:---:|:---:|:---:|:---:|:---:|:---|:---|:---:|
| **`DQMDBG`** | 31 | 0 | `0x000f5480` | `0x000fd480` | 16.00 MiB | **NO** (-22.74MB) | Diagnostic Quality Monitoring | Overruns into `VBMETA` & `METADATA` | **HARD NO-GO** |
| **`USERDATA`** | 43 | 0 | `0x01b98800` | End of LUN 0 | Dynamic (>100GB)| **YES** | Android `/data` encrypted filesystem | Destroys FBE superblocks & sboot footer | **NO-GO** |
| **`BOTA`** | 14 | 0 | `0x00020400` | `0x0003c400` | 56.00 MiB | **YES** (+17.26MB) | Bootloader OTA staging container | `sboot` parses BOTA magic on reboot | **HARD NO-GO** |
| **`KEYREFUGE`** | 30 | 0 | `0x000db480` | `0x000f5480` | 52.00 MiB | **YES** (+13.26MB) | Knox Vault / TEE Keystore Backup | Invalidation of hardware Knox keys | **HARD NO-GO** |
| **`DEBUG`** | 36 | 0 | `0x0011d588` | `0x0015d588` | 128.00 MiB | **YES** (+89.26MB) | Samsung `sec_debug` ramdump/history | Clobbers kernel crashdump & debug log | **NO-GO** |
| **`CACHE`** | 41 | 0 | `0x01ad0800` | `0x01b7f800` | 350.00 MiB | **YES** (+311.26MB)| Legacy recovery / OTA cache | Triggers recovery reformat on boot | **NO-GO** |
| **`METADATA`** | 34 | 0 | `0x000fd580` | `0x0011d580` | 64.00 MiB | **YES** (+25.26MB) | dm-default-key encryption metadata | Immediate loss of disk encryption keys | **HARD NO-GO** |
| **`RESERVED`** | 37 | 0 | `0x0015d588` | `0x0015d800` | 0.31 MiB | **NO** | Unused alignment padding | Insufficient capacity | **NO-GO** |

### Unallocated Extents Audit:
Scanning for gaps between all 49 partitions across all five UFS LUNs:
- **LUN 0**: Contiguously packed. Only two minor gaps exist: `0x000000 .. 0x000006` (24 KiB) and `0x000108 .. 0x000400` (2.97 MiB). There are **zero unallocated gaps $\ge$ 38 MB** on LUN 0.
- **LUN 1 (Boot LU 1)**: Entire LU is 4.00 MiB (`FLD`). No free space.
- **LUN 2 (Boot LU 2)**: Entire LU is 4.00 MiB (`BOOTLOADER2` + `DDI`). No free space.
- **LUN 3 (RPMB / CPEFS)**: Entire LU is 6.00 MiB (`CPEFS`). No free space.
- **LUN 4 (Secure LU 4)**: Total capacity is 17.00 MiB (`LDFW` 8MB + `TZSW` 2MB + `TZAR` 6MB + `SSP` 1MB). No free space.

---

## 3. In-Depth Subsystem & Data-Preservation Analysis

### 3.1 Why `DQMDBG` is an Immediate Fatal Hazard
`DQMDBG` (`dqmdbg.img`) is Samsung's Device Quality Management diagnostic telemetry partition.
- **Physical Extent**: Start block `0x1ea90` (sector `0x000f5480`), block count `0x1000` (sector count `0x8000`).
- **Exact Size**: Exactly `16,777,216` bytes (16.00 MiB).
- **The 38 MB Collision**:
  The 12-image bundle requires `38,741,504` bytes (`0x024F2600` / 75,667 sectors).
  Writing this bundle starting at `DQMDBG` (`0x000f5480`) extends to:
  $$\text{End Sector} = 0x000f5480 + 75667 = 0x00107c13$$
  This causes an uncontrolled overwrite of three critical downstream partitions:
  1. `VBMETA` (`0x000fd480 .. 0x000fd500`, 64 KiB): **Destroyed**. Android Verified Boot root-of-trust hashes wiped.
  2. `VBMETA_SYSTEM` (`0x000fd500 .. 0x000fd580`, 64 KiB): **Destroyed**. System AVB descriptors wiped.
  3. `METADATA` (`0x000fd580 .. 0x0011d580`, 64 MiB): **First 42,643 sectors (20.8 MiB) destroyed**. FBE encryption keys wiped.
- **Conclusion**: `DQMDBG` cannot be used as a scratch target under any circumstance.

### 3.2 Why `USERDATA` is Non-Disposable
- In modern Android, `USERDATA` hosts the File-Based Encryption (FBE) cryptographic storage.
- Disassembly of `sboot.bin` at VA `0xf49650d4` reveals an explicit bootloader validation routine:
  ```text
  0xf49650d4: "USERDATA\0%s : Error validating footer (%s)\n"
  ```
- Overwriting the start of `USERDATA` wipes the filesystem superblock (ext4 or f2fs) and the cryptographic footer. On the next reboot, Android's `init` fails to mount `/data`, tripping Rescue Party into recovery and demanding a full data wipe.

### 3.3 The `BOTA` Self-Update Trap
- `BOTA` stands for Bootloader Over-The-Air update staging.
- Disassembly of `sboot.bin` at VA `0xf494ae58` and `0xf494833e`:
  ```text
  0xf494ae58: "BOTA partitions in PIT\n"
  0xf494833e: "BOTA UPDATE Success\0"
  0xf4969553: "BOTA Update Failed\0"
  ```
- Correction: an earlier draft quoted `0xf494ae58` as a BOTA header-magic format string. That is wrong; the string at `0xf494ae58` is `"BOTA partitions in PIT\n"`. The presence of these strings establishes that `sboot` has a BOTA update path, but it does **not** by itself prove the header-parse claim; treat the exact reboot behaviour as unproven.

---

## 4. Test Coverage Limitations of a Single LUN-0 Scratch Target

The production flash pipeline writes across three distinct physical UFS Logical Units:
- **LUN 1**: `fld.bin` (First-stage Loader Device, sector 0)
- **LUN 0**: `sboot.bin`, `up_param.bin`, `keystorage.bin`, `harx.bin`, `dtp.bin`, `uh.bin`, `vbmeta.img`
- **LUN 4**: `ldfw.img`, `tzsw.img`, `tzar.img`, `ssp.img` (Secure EL3 firmware)

If a scratch write is executed against a large LUN-0 partition (such as `DEBUG` or `CACHE`), it leaves the most critical failure points completely unexercised:

```
PROPOSED SCRATCH TEST (LUN 0 ONLY):
[ Host Staging ] ──► [ blk_bwrite(LUN 0, sector X, count Y) ] ──► [ Warm Reset ]
                                 │
                         What is NOT tested:
                         ├── LUN 1 (Boot LU 1) Addressing & Write Access
                         ├── LUN 4 (Secure LU 4) Addressing & Write Access
                         ├── UFS LU Switching in bio_open ("scsi1", "scsi4")
                         ├── Sector 0 LBA Boundary Writing
                         └── Hardware Write Protection Bits on Boot/Secure LUs
```

1. **LUN Switching Inaction**:
   - The LK block layer acquires device handles via `bio_open("scsi" + lun)` (`0xf4847164`).
   - A single-target scratch test on LUN 0 executes only `bio_open("scsi0")`. It never tests whether the driver can transition between LUN 1 $\to$ LUN 4 $\to$ LUN 0 across successive chunks without descriptor corruption.
2. **UFS Hardware Write-Protection (WP)**:
   - In UFS specifications (JESD220), Boot Logical Units (LUN 1) and secure LUs (LUN 4) commonly have hardware write protection enabled (`bBootLunEn`, `bLUWriteProtect = 0x01` or `0x02`).
   - A successful write to LUN 0 provides **zero evidence** that LUN 1 or LUN 4 will accept write commands. If LUN 1 or 4 is write-protected in hardware, the production flash will fail on chunk 1.
3. **Sector 0 LBA Geometry**:
   - `fld.bin` and `ldfw.img` write starting at sector `0x000000` of their respective LUNs. A scratch write at a high sector offset on LUN 0 does not test sector 0 boundary conditions.

### 4.4 Missed Qualification Option: Read-Identical-Write Probe on LUN 1 / LUN 4

The scratch-partition framing above assumes qualification requires writing *new* data to a disposable region. For the specific unknowns that matter — "will LUN 1 / LUN 4 accept `blk_bwrite`, and does LUN switching work?" — there is a much safer probe that this review initially omitted:

1. Host reads sector `S` from the target LUN (read is already hardware-proven).
2. Host writes the **identical bytes** back to sector `S` with `blk_bwrite`.
3. Host reads sector `S` again in a separate session and compares.

If the read-back matches, the controller accepted a write to that LUN and the driver handled the LUN transition. If the LUN is hardware write-protected, the write returns an error (or the read-back differs), which is diagnostic rather than destructive. Because the content is unchanged, a successful probe is byte-identical to the original and does not brick the partition, even on `FLD` or `LDFW`.

Caveats:
- It still performs a physical program cycle on a critical LUN, so it needs explicit operator approval and a full pre-probe image of the sector.
- It tests a single sector, not sustained throughput; it qualifies **access and LUN switching**, not the 38 MB endurance question.
- A failed write may leave the sector in an indeterminate state, so the pre-probe read must be stored and a recovery re-write prepared.

This probe is the most direct way to retire the two largest blind spots (LUN 1 and LUN 4 write access) without a disposable 38 MB region, and should be considered before any large scratch run.

---

## 5. Static Code Review of `payload_writeonly.S`

Static analysis of [payload_writeonly.S](file:///home/kali/Desktop/samsung_m35/repo/m356b-key2-research/tools/payloads/payload_writeonly.S) (`83 lines`):

### 5.1 Call Sequence & Chunk Sizing
- **Entry Count**: `w20` loaded from table header `[x19, #8]` (`0xC5200008`). For the 12-image bundle, `build_flash_table()` generates **46 chunk entries**.
- **Chunk Sizing**: Chunks are sized at `0xFF000` bytes (1,044,480 bytes = 2,040 sectors of 512B), with final partition remainders padded to 512 bytes.
- **Total Bytes Written**: `38,741,504` bytes (`0x024F2600`).
- **Loop Invocation**:
  ```assembly
  0x1c: ldr  x0, [x21]        // DRAM source address (0xC5300000..)
  0x20: ldr  w1, [x21, #16]   // LUN (1, 0, or 4)
  0x24: ldr  w2, [x21, #8]    // Target sector
  0x28: ldr  w3, [x21, #12]   // Transfer count in bytes (<= 0xFF000)
  0x2c: blr  x16              // blk_bwrite (0xf48474f0)
  ```
  The argument registers strictly match the LK ABI: `x0=buf`, `w1=lun`, `w2=sector`, `w3=bytes`.

### 5.2 Buffer Layout & Collision Elimination
- Table Base: `0xC5200000 .. 0xC52005D0` (1,488 bytes).
- Staged Data: `0xC5300000 .. 0xC77F2600` (38.74 MB).
- Mailbox: `0xE0002000 .. 0xE0002008`.
- Code & Stack: Entry at `0xE0001000`, Stack at `0xE0100000`.
- **Verdict**: Unlike `payload_multiflash.S`, `payload_writeonly.S` completely omits readback Phase 2. There is no hardcoded verify buffer collision.

### 5.3 Error Handling & Fail-Closed Logic
- Lines 41-44:
  ```assembly
  ldr   w10, [x9]
  orr   w10, w10, w0
  str   w10, [x9]
  cbnz  w0, 2f            // Stop immediately on first failed write
  ```
- **Verdict**: Fail-closed logic is verified. If any write returns non-zero, the loop terminates immediately, preventing subsequent chunk writes.

### 5.4 DMA & Memory Assumptions
- The payload runs with `SCTLR_EL1.M = 0` (MMU off) and `SCTLR_EL1.C = 0` (data cache off). The staged bytes were written into DRAM earlier by the LK USB/download path (DMA), not by the payload's own cached stores, so there is no dirty D-cache line in the payload that needs cleaning. An in-payload D-cache clean is therefore **not required** for this transfer model; the earlier draft's assertion that one is pending is incorrect.
- What remains unproven is narrower: whether the UFS controller sustains 46 consecutive `blk_bwrite` DMA transactions in this state without a descriptor-ring stall. That is a driver/controller-endurance question, not a cache-coherency one.

### 5.5 Reset & Evidence Preservation
- Lines 66-77 arm the PARAM status, then arm `INFORM3` (`0x1186080c = 0x12345601`) and trigger a warm reset via `0x11863c00 |= 2`.
- Before the reset, the payload persists its completion code to **PARAM item `0x30`** via `param_set(0x30, status, save=1)` (`0xf485e5e0`). Item `0x30` is the one PARAM slot proven to survive reset (sections 12/18); items `0x31..0x3f` are re-defaulted at boot and `0x40..0x49` are the kernel command line.
- The completion code (`0x600d` / `0xdead`) and write error OR are *also* written to DRAM at `0xE0002000`, but that is best-effort: post-reset DRAM readback is perturbed and non-dependable (§42). The durable signal is PARAM item `0x30`, read back from the host on the next Download Mode entry.
- The host cannot query `0xE0002000` over USB before the reset; PARAM item `0x30` is the replacement for that lost channel.

---

## 6. Static vs Hardware-Proven Boundaries

| Capability / Property | Status | Basis of Evidence |
| :--- | :---: | :--- |
| **V3 Two-Request Staging (38 MB)** | **Hardware-Proven** | `0x1AF0000` + `0xA10000` staged at `0xC5300000`, matched byte-exact |
| **Pre-Reset Bundle Hash (74 chunks)** | **Hardware-Proven** | `payload_verifybundle.S` confirmed XOR of all 74 chunk hashes = 0 |
| **Single Block Write (1 KiB)** | **Hardware-Proven** | `blk_bwrite` proven byte-exact on test sectors `0x1000`/`0x1008` (§21) |
| **Sustained Multi-Chunk Write (38 MB)** | **Unproven** | 46 consecutive `blk_bwrite` calls in MMU-off mode never run on device |
| **LUN 1 & LUN 4 Hardware Write-Access** | **Unproven** | UFS write protection / RPMB lock status on LUN 1/4 unknown |
| **LUN Switching in MMU-off Loop** | **Unproven** | Consecutive writes across `scsi1` $\to$ `scsi0` $\to$ `scsi4` never tested |
| **Fail-Closed Abort on Real Error** | **Unproven (Hardware)**| Verified by static disassembly and unit tests; never tripped on device |
| **PARAM Durable Status (item 0x30)** | **Hardware-Proven** | `param_set(0x30, status, save=1)` from MMU-off payload survives reset (sections 12/18) |
| **INFORM3 Re-entry on Corrupted BL** | **Unknown / Inference** | No hardware test. Static reasoning suggests BL1 must authenticate `sboot.bin`/`fld.bin` before honoring `INFORM3`, so a corrupted early BL likely loses Download Mode, but this is not proven. |

---

## 7. Final Recommendations & Roadmap

1. **Reject Production Bootloader Flashing (NO-GO)**:
   - Flashing re-signed bootloader images before KEY2 is fused remains an irreversible brick hazard.
   - Flashing stock bootloader images directly to production partitions (`FLD`, `BOOTLOADER`, `LDFW`) carries fatal risk if a driver stall occurs during LUN 1 or LUN 4 writes.
2. **Reject False "Scratch" Targets**:
   - `DQMDBG` must be permanently disqualified due to physical size insufficiency (16 MiB vs 38.74 MB).
   - `USERDATA` and `BOTA` must not be used due to subsystem self-update and encryption corruption hazards.
3. **Safe Qualification Path (If Hardware Testing Resumes)**:
   - First, run the **read-identical-write probe** from section 4.4 against one safe sector each on LUN 1 and LUN 4. It retires the LUN-write-access and LUN-switching unknowns with unchanged content, so it is far safer than a bulk scratch run. It still needs operator approval and a pre-probe sector image.
   - Only if sustained-throughput qualification is separately deemed necessary:
     - Target only **`CACHE` (`0x01ad0800`, 350 MiB)** or **`DEBUG` (`0x0011d588`, 128 MiB)** on LUN 0. Both are recoverable (recovery recreates `CACHE`; `DEBUG` is ramdump space), so this is not a brick risk.
     - Dump the existing partition sectors to the host first.
     - Acknowledge that this test **only** qualifies LUN 0 DMA throughput; it does **not** qualify LUN 1 or LUN 4 write readiness.
   - Production partition writes must remain strictly blocked until Milestone 4 (KEY2 trust-chain transition) is reached and explicitly approved.
