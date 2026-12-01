# M35 KEY2 Fuse Runbook (HISTORICAL — executed once; device bricked)

**Device**: Samsung Galaxy M35 5G (`SM-M356B`), Exynos 1380 (`s5e8835`), stock `M356BXXU8DZE3`.
**Status**: **HISTORICAL.** This runbook was executed once (`--irreversible`);
the device hard-bricked (no power, no USB, no Download Mode). See
`M35_FUSE_ATTEMPT_1.md` §7 for the outcome and
`KEY2_FUSE_STEP_BY_STEP.md` for the reusable procedure and the changes to make
on the next device. The fuse is irreversible; this document is not an
invitation to repeat it as written.
**Grounding**: KEY2_FUSE_ANALYSIS.md (sections 12/18/19/42/45), M35_FUSE_CRYPTOGRAPHIC_AUDIT.md, M35_PAYLOAD_FUSEFLASH_AUDIT.md.

---

## 0. Multi-Partition Non-Atomic Trust-Chain Transition

The boot chain is `BL0 (ROM) -> fld.bin (ST1) -> sboot.bin/LK (ST2)`.  BL0 verifies
`fld.bin` against the fused KEY2; `fld.bin` carries the `st2r`/`st2t` public keys
that verify `sboot.bin` and the rest of the secure firmware set.

Two hard architectural realities govern this transition:

1. **Non-Atomic Trust Chain**:
   Updating `fld.bin` (LUN 1) and `sboot.bin` (LUN 0) requires separate, independent
   UFS block writes. Placing `sboot.bin` last does **not** provide transactional protection.
   `fld.bin` contains the public root keys required to authenticate `sboot.bin`. If `fld.bin`
   is written and any subsequent write fails (or vice versa), the device is left with an
   incompatible pair of trust-chain components, rendering the boot chain unbootable.
2. **Mutual Incompatibility Across the Fuse Boundary**:
   - The re-signed bootloader is rejected by BL0 until KEY2 is fused.
   - The stock bootloader is rejected by BL0 once KEY2 is fused.

Therefore, fuse and flash are tightly coupled in a single session with no intervening reboot.
However, **sequencing is critical**: the payload must fully validate the staged bundle, flash
table, memory boundaries, and execution preconditions *before* initiating any irreversible
OTP programming operations.

---

## 1. Prerequisites (all must be complete before any device action)

### 1.1 Fresh keyset (mandatory)
- Generate a **new** KEY2 (32-byte HMAC secret), `st1`, `st2r`, `st2t` key set.
- **Never** reuse the repository test key. The fresh key material lives only in
  the local operator workspace (`<local keyset>/`), never committed to the repo.

### 1.2 Re-signed image set
- Re-sign `fld.bin` (ST1, CodeSigner v5 type 4) so its ST1 footer carries the
  fresh `st2r`/`st2t` public keys and an HMAC = `HMAC-SHA512(KEY2, st1_pub[:136])[:32]`.
- Re-sign the 8 ST2 images with `st2r`/`st2t` (`sboot.bin`, `ldfw.img`,
  `tzsw.img`, `tzar.img`, `harx.bin`, `keystorage.bin`, `uh.bin`, `vbmeta.img`).
- `dtp.bin`, `ssp.img`, `up_param.bin` are unsigned data — copied unchanged.

### 1.3 Offline cryptographic proof (repeat for the fresh key)
- Verify `HMAC-SHA512(KEY2, st1_pub[:136])[:32]` equals the HMAC in the freshly
  re-signed `fld.bin`.
- Verify every ST1/ST2 ECDSA signature (the same `cs.py` pass used in
  M35_FUSE_CRYPTOGRAPHIC_AUDIT.md section 3).
- Do **not** proceed on "looks right"; the triangle must be mathematically closed.

### 1.4 Combined payload requirements & precondition enforcement
Any production payload must enforce strict internal integrity boundaries before invoking
irreversible SMC calls:

1. **Precondition & Table Validation (Before Any Fuse)**:
   - Validate flash table magic, entry count, LUN allocations, destination sectors, and transfer lengths.
   - Validate that table source pointers fall strictly within the verified DRAM staging range (`0xC5300000..0xC7800000`).
   - Validate `otp_data` structure: check 64-byte alignment, zero-padding, `key_len == 0x20`, and verify that `checksum == crc32(key)`.
2. **SMC Invocation Sequence**:
   - `SMC 0xC2001014`, `x1=0x16` (`OTP_WRITE_KEY2`), `x2=&otp_data`.
   - `SMC 0xC2001014`, `x1=0x17` (`OTP_USE_KEY2`), `x2=0`.
3. **Diagnostic Status Read**:
   - `SMC 0xC2001014`, `x1=0x101` (`USE_ROM_SEC_BOOT_KEY` read).
   - Recorded strictly for post-mortem diagnostics. **Non-gating**: post-fuse return polarity is unverified, so any value change cannot be treated as a definitive success criterion.
4. **Flash Execution**:
   - Execute block writes across partitions using the validated table.
5. **Fault Handling**:
   - If a flash failure occurs post-fuse, **do not warm-reset**. Resetting into a broken or partial trust chain guarantees a permanent brick. The payload must halt/spin to preserve CPU and DRAM state.

### 1.5 Host staging (`tools/fuse_flash.py`)

The host driver builds and stages everything `payload_fuseflash.S` consumes,
then triggers it in one session:

- builds the flash table (magic `0x45535546`, count, `total_bytes`,
  `expected_fnv32`, then the 32-byte entry descriptors) at `0xC5200000`;
- stages the resigned bundle contiguously at `0xC5300000` (`sboot.bin` last);
- builds and stages `otp_data` (KEY2 + `crc32`) at `0xE0002000`;
- stages `payload_fuseflash.bin` at `0xE0001000` and arms the trampoline.

`--dry-run` builds and verifies the table/`otp_data`/bundle locally with no
device contact.  The actual fuse requires `--irreversible` in addition to the
operator go-ahead.

**Before any `--irreversible` run, `--selftest` must pass.**  It stages a
deliberately invalid table (magic = 0) plus the real `otp_data` and payload,
so PRE-FLIGHT 1 must abort and reset with `marker=0x1ff, reason=1`; it cannot
fuse.  This proves the exact hardware staging path executes the payload.
Every real run also reads the status mailbox (`0xE0003000`) immediately after
the reset, before any other payload can reuse that DRAM.

See `docs/M35_FUSE_ATTEMPT_1.md` for the first authorized attempt, the
missing-stack defect it exposed, and the evidence that no fuse occurred.

---

## 2. Failure Modes and Risk Boundaries

| # | Point | Condition | Theoretical Outcome | Reality / Operational Constraint |
|:---:|:---|:---|:---|:---|
| 1 | Precondition failure | Bad table, bad CRC, bad alignment | Abort before SMC | Safe. Zero side effects; reboot boots stock BL. |
| 2 | `0x16` SMC returns error | Write failure / reject | **Unverified** | **Assumption alert**: A non-zero return does not prove zero hardware side effects occurred. Recovery cannot be guaranteed. |
| 3 | `0x17` SMC returns error | Enable failure | **Unverified** | **Assumption alert**: It cannot be assumed the use-key bit remains unset if an error is returned mid-operation. |
| 4 | Flash write failure | Mid-flash UFS error | Incompatible trust chain | **BRICK**. Flash writes are non-atomic. Device holds mismatched BL1/BL2 or truncated images. |
| 5 | Post-flash reboot | Boot ROM authentication | BL0 halts | **BRICK**. EUB recovery requires physical PCB teardown and test-point grounding, and still enforces KEY2. |

---

## 3. Open Architectural & Engineering Items

1. **`0x101` Confirm Semantics**: The unfused baseline read returns `0`. The exact return code and bitfield polarity representing "KEY2 active" in EL3 are uncharacterized. It remains purely diagnostic.
2. **SMC Error & Write Semantics**: EL3 error-handling behavior during `0x16`/`0x17` write attempts is unverified. Return codes cannot be assumed to indicate clean rollback.
3. **Payload Self-Validation**: ~~The payload must implement self-contained structural, boundary, and checksum validation~~ — **implemented** in `payload_fuseflash.S` (table magic + count + entry bounds, `otp_data` CRC32 + padding, bundle FNV-1a-32; see M35_PAYLOAD_FUSEFLASH_AUDIT.md section 5).
4. **No Destructive Reset on Failure**: ~~The abort handler must be modified~~ — **implemented**: pre-flight failures reset (safe), all post-fuse failures (`0x16`/`0x17`/flash) **HALT**.
5. **Fresh-Key Resigning Pipeline**: ~~Standalone verification tooling must validate the fresh keyset and re-signed image set offline before staging~~ — **implemented** (`tools/generate_fresh_keys.py`, `tools/resign_bundle.py`, `tools/verify_candidate_bundle.py`, `tools/test_fresh_pipeline.py`; 69 independent offline checks + negative fault-injection tests, commit `874a255`).  The remaining code gap — a host driver for the new table/`otp_data` staging — is closed by `tools/fuse_flash.py`.

---

## 4. Authority

This document is a technical specification and does **not** authorize the fuse operation.
The fuse remains **STRICTLY PROHIBITED**.
