# Technical Audit: Combined Fuse+Flash Payload (`payload_fuseflash.S`)

**Target**: `tools/payloads/payload_fuseflash.S` (Commit: `1396a7c`)  
**Platform**: Samsung Galaxy M35 5G (`SM-M356B`), Exynos 1380 (`s5e8835`)  
**Scope**: Static assembly review, architectural integrity boundary analysis, and failure mode assessment.  
**Operational Status**: **DRAFT / NEVER RUN ON HARDWARE**. FUSE OPERATION IS STRICTLY PROHIBITED.

---

## 1. Executive Summary

A static engineering review of `payload_fuseflash.S` reveals critical architectural vulnerabilities and unjustified assumptions. While the payload is key-free in source and correctly treats the `0x101` read selector as non-gating, it fails to enforce necessary internal integrity boundaries before executing irreversible hardware operations.

Most critically, the payload **reverses the safest execution order**: it programs and enables KEY2 *before* validating the flash table or confirming the completeness of the flash bundle, and unconditionally warm-resets the SoC if a flash error occurs.

---

## 2. Detailed Static Review Findings

### Finding 1: Insufficient OTP Structure Validation (Severity: CRITICAL)
- **Code Reference**: Lines 47–49
  ```armasm
  ldr     w8, [x20, #0x80]        // key_len
  cmp     w8, #0x20
  b.ne    abort_keylen
  ```
- **Vulnerability**: The payload only inspects `key_len == 0x20`. It performs **zero internal validation** of:
  1. The pre-calculated CRC32 checksum at `+0x84` (`data.checksum == crc32(key)`).
  2. The 96-byte zero-padding field (`+0x20..+0x7F`).
  3. The 24-byte reserved trailer (`+0x88..+0xBF`).
  4. Buffer alignment (the structure must be strictly 64-byte aligned for cache maintenance).
- **Impact**: Passing an unverified or corrupted DRAM buffer directly to EL3 risks triggering external aborts, memory corruption, or undefined behavior in Secure Monitor space.

---

### Finding 2: Unchecked Trust in External Flash Table (Severity: CRITICAL)
- **Code Reference**: Lines 98–114
  ```armasm
  movz    x20, #0x0000
  movk    x20, #0xc520, lsl 16
  ldr     w22, [x20, #8]          // entry count
  add     x21, x20, #0x10         // first entry
  flash_loop:
  cbz     w22, flash_done
  ...
  ldr     x0, [x21]               // src
  ldr     w1, [x21, #16]          // lun
  ldr     w2, [x21, #8]           // sector
  ldr     w3, [x21, #12]          // bytes
  blr     x16                     // blk_bwrite
  ```
- **Vulnerability**: The flash loop blindly reads whatever data is staged at `0xC5200000`. It contains:
  1. No header magic verification.
  2. No sanity limits on `entry_count` (e.g., verifying `w22 == 12`).
  3. No bounds-checking on source pointers (`x0` must be strictly within `0xC5300000..0xC7800000`).
  4. No LUN validation (`w1` restricted to valid LUNs: 0, 1, 4).
  5. No sector or length validation against known PIT partition limits.
- **Impact**: A malformed, shifted, or unpopulated table in DRAM causes `blk_bwrite` to write garbage data to arbitrary UFS sectors across arbitrary LUNs *after* KEY2 has already been enabled.

---

### Finding 3: Write-Buffer Path Remains Unvalidated (Severity: CRITICAL)
- **Architectural Fact**: The non-destructive SMC read probe (`payload_smcprobe.S`, commit `1fdbb84`) demonstrated that `smc #0` with selectors `0x101`, `0x112`, and `0x113` traps to EL3 and returns without hanging.
- **The Gap**: Read selectors pass arguments purely in registers (`x1`, `x2=0`, `x3=0`). They provide **zero evidence** that EL3 can safely dereference, map, or parse the staged 192-byte DRAM buffer passed in `x2` for selector `0x16`.
- **Impact**: Invoking `0x16` with an unvalidated pointer path risks an unhandled Data Abort in EL3, which immediately freezes the core without returning or recording diagnostic state.

---

### Finding 4: Unjustified Assumptions Regarding SMC Error Semantics (Severity: CRITICAL)
- **Code Reference**: Lines 64, 79
  ```armasm
  cbnz    w0, abort_write
  ...
  cbnz    w0, abort_enable
  ```
- **Vulnerability**: The payload assumes that a non-zero return code from `0x16` or `0x17` implies that no irreversible hardware state change occurred, and therefore the device can safely reboot into stock firmware.
- **Engineering Reality**: In the absence of complete EL3 static disassembly:
  1. A failure return code could indicate an error encountered *after* partial fuse burning.
  2. A failure in `0x17` could occur after the use-key bit was already toggled in silicon.
  3. Neither failure return can be assumed to guarantee a clean, non-destructive rollback.

---

### Finding 5: Flash Failure Unconditionally Causes Hardware Reset (Severity: CRITICAL)
- **Code Reference**: Lines 137–163
  ```armasm
  abort_flash:
      movz    x19, #0x0000
      movk    x19, #0xe000, lsl 16
      add     x19, x19, #0x3000
      str     w0, [x19, #0x14]        // flash error return
      mov     w8, #4                  // reason 4 = flash failed (unrecoverable)
      str     w8, [x19, #0x10]
  abort_mark:
      ...
      mov     w8, #0x1ff
      str     w8, [x19]
  do_reset:
      // Arms INFORM3 and triggers warm reset
  ```
- **Vulnerability**: If `blk_bwrite` fails at any point in the flash loop (after KEY2 has been enabled in step 3), the handler records the error in DRAM and then **proceeds directly into warm reset (`do_reset`)**.
- **Impact**: Resetting after KEY2 is enabled while flash is incomplete guarantees a permanent, unbootable hard brick. Under no circumstances should a payload execute a reset following a post-fuse flash fault. The payload must halt (`1: b 1b`) to preserve memory and hardware state for debugging.

---

### Finding 6: `sboot.bin` Last Does Not Provide Transactional Protection (Severity: HIGH)
- **Code Reference**: Line 95
- **Fallacy**: The runbook previously asserted that writing `sboot.bin` last ensures the stock bootloader remains valid until the final write completes.
- **Architectural Reality**: `fld.bin` (LUN 1) houses the root public keys (`st2r`, `st2t`) that authenticate `sboot.bin` (LUN 0) and the downstream trustlets. Because UFS block writes are non-atomic and span separate LUNs:
  - If `fld.bin` is updated with re-signed keys and a subsequent write fails, the device holds re-signed keys in `fld.bin` but stock binaries in `sboot.bin`. BL1 will reject stock `sboot.bin`.
  - Conversely, if `sboot.bin` were updated first, BL1 holding stock keys would reject re-signed `sboot.bin`.
- **Conclusion**: There is no "safe" write ordering. Writing multiple partitions across distinct LUNs is a non-transactional trust-chain transition with an irreducible failure window.

---

### Finding 7: Diagnostic-Only Nature of Selector `0x101` (Severity: HIGH)
- **Code Reference**: Lines 83–94
- **Evaluation**: The payload correctly avoids branching or gating on the return of `0x101`. Because the post-fuse return value and polarity of `0x101` (`USE_ROM_SEC_BOOT_KEY`) on retail silicon are unknown, treating a non-zero return as a success gate would introduce a false-abort hazard (potentially aborting after a valid fuse operation).
- **Runbook Correction**: The runbook's earlier claim that any non-zero change confirms activation must be discarded; the read is strictly diagnostic telemetry.

---

## 3. The Inverted Sequencing Hazard

The current execution flow in `payload_fuseflash.S` is:
```
[1. Check key_len] ──> [2. Write KEY2] ──> [3. Enable KEY2] ──> [4. Flash Bundle] ──> [5. Reset]
```
This is the **reverse of defensive engineering**. Once Step 3 completes, silicon is permanently committed to KEY2. Any subsequent failure in Step 4 results in a bricked board.

### Required Architecture: Complete Pre-Validation Boundary
Before a single SMC instruction is executed:
1. **Flash Table Pre-Validation**: Verify table magic, partition count, sector limits, and address bounds.
2. **Bundle Integrity Verification**: Verify SHA-256 digests or CRC of all staged binaries in DRAM.
3. **Structure Pre-Validation**: Verify `otp_data` alignment, zero-padding, length, and CRC32.
4. **Execution Gate**: Only if all integrity checks pass 100% does execution proceed to the irreversible fuse calls.

---

## 4. Hardware Test Plan Constraints

1. **No Invalid-CRC Probing**: Passing an intentionally corrupted CRC to selector `0x16` is **prohibited**. Without complete reverse engineering of EL3 control flow, it cannot be proven that input validation occurs before charge-pump activation or state change.
2. **No Hardware Write Invocations**: Neither selector `0x16` nor `0x17` may be invoked on hardware.
3. **Device State**: Device must remain in Download Mode on stock, unfused firmware.

---

## 5. Resolution (payload rewritten)

`payload_fuseflash.S` was rewritten to implement the required pre-validation
boundary and correct fault handling.  Status of each finding:

| Finding | Resolution |
|:---:|:---|
| 1 (otp_data validation) | **Fixed** — now verifies `key_len`, `crc32(key)==checksum`, and the 96/24-byte zero padding before any SMC. |
| 2 (table blindly trusted) | **Fixed** — now checks table magic (`0x45535546`), count `[1,46]`, and per-entry bounds (src in staging range, bytes `[1,0xFF000]`, lun in `{0,1,4}`). |
| 3 (write-buffer path unvalidated) | **Unchanged** — architectural; the read probe cannot validate EL3's `x2` buffer dereference. |
| 4 (SMC error semantics assumed) | **Mitigated** — `0x16`/`0x17` non-zero now **HALT** (no reset), acknowledging that clean rollback is not guaranteed. |
| 5 (flash failure resets) | **Fixed** — flash failure now **HALT**s (never resets). |
| 6 (sboot-last not transactional) | **Unchanged** — architectural; the trust-chain transition is non-atomic. |
| 7 (0x101 diagnostic only) | **Confirmed** — remains recorded, non-gating. |
| §3 inverted sequencing | **Fixed** — all validation now precedes the first SMC; bundle integrity is a FNV-1a-32 check (cheaper than SHA-256, adequate for staging-corruption detection). |

The rewrite is still a **DRAFT**, has never run on hardware, and does not
authorize the fuse.  Findings 3 and 6 remain irreducible.
