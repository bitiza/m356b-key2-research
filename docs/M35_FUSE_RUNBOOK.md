# M35 KEY2 Fuse Runbook (DRAFT — review required, not for execution)

**Device**: Samsung Galaxy M35 5G (`SM-M356B`), Exynos 1380 (`s5e8835`), stock `M356BXXU8DZE3`.
**Status**: **DRAFT.** The fuse is **PROHIBITED** until the operator reviews this
document, authorizes it, and a fresh keyset has been prepared.
**Grounding**: KEY2_FUSE_ANALYSIS.md (sections 12/18/19/42/45), M35_FUSE_CRYPTOGRAPHIC_AUDIT.md.

---

## 0. Why this is a single-session operation

The boot chain is `BL0 (ROM) -> fld.bin (ST1) -> sboot.bin/LK (ST2)`.  BL0 verifies
`fld.bin` against the fused KEY2; `fld.bin` carries the `st2r`/`st2t` public keys
that verify `sboot.bin` and the rest of the set.

Two hard constraints follow:

1. **The re-signed LK is not accepted until KEY2 is fused** — flashing resigned
   images before the fuse makes BL0/BL1 reject them (brick).
2. **The stock LK is not accepted once KEY2 is fused** — fusing and then
   rebooting with the stock `fld.bin`/`sboot.bin` still installed makes BL0
   reject them (brick).

Therefore fuse and flash must happen **in the same session with no intervening
reboot**: write KEY2 → enable KEY2 → confirm → flash the resigned set → then (and
only then) reset.  This requires a single combined payload; the standalone
`payload_fuse.bin` (which resets after fusing) and the standalone flash payload
(which assumes an already-valid BL) are each insufficient on their own.

---

## 1. Prerequisites (all must be complete before the device is touched)

### 1.1 Fresh keyset (mandatory)
- Generate a **new** KEY2 (32-byte HMAC secret), `st1`, `st2r`, `st2t` key set.
- **Never** reuse the repository test key.  The fresh key material lives only in
  the local workspace (`<local keyset>/`), never in the repo.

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

### 1.4 Combined payload
Build a single MMU-off EL1 payload that performs, in order, with an
abort-on-error path at every step:

1. `SMC 0xC2001014`, `x1=0x16` (`OTP_WRITE_KEY2`), `x2=&otp_data` → write KEY2.
   `otp_data` layout (192 B, 64-byte aligned): 32 B key + 96 B zero pad +
   `key_len=0x20` @+0x80 + `crc32(key)` @+0x84 (see audit §2.3).
2. `SMC 0xC2001014`, `x1=0x17` (`OTP_USE_KEY2`), `x2=0` → enable KEY2.
3. Confirm: re-read `x1=0x101` (`USE_ROM_SEC_BOOT_KEY`); a changed (non-zero)
   return vs. the unfused baseline of `0` indicates the fuse took.  **If the
   state did not change, halt before flashing** (reboot still boots stock).
4. Flash the re-signed set via the proven `blk_bwrite` loop (`0xf48474f0`),
   `sboot.bin` **last** (same order as the hardware-verified stock flash,
   KEY2_FUSE_ANALYSIS.md §45).
5. Arm `INFORM3 = 0x12345601` (`0x1186080c`) and warm-reset (`0x11863c00 |= 2`).

Result words (best-effort) to DRAM `0xE0002000`; the SMC return codes are the
authoritative in-payload gate (a non-zero `0x16`/`0x17` return must abort before
the flash loop).

### 1.5 Device state
- **Unfused**, stock DZE3 content, booted into Download Mode (`04e8:685d`),
  fresh LOKE session (never a consumed session).

### 1.6 Host tooling
- `m35_exec.py` at the mirrored `tools/` copy (with the `stage_matched_bytes`
  `block=0x100000` fix from commit `2f6bafb`).
- The combined payload assembled and its table/bundle staged and
  pre-verified in DRAM (`payload_verifybundle`) before any fuse.

---

## 2. Execution sequence (single session)

1. Power the device into Download Mode; confirm a fresh `04e8:685d` handshake.
2. Stage the resigned bundle + flash table (two budget-compliant requests via
   `split_matched`, ~38 MB) and verify it byte-exact in DRAM **before** fusing.
3. Stage the combined fuse+flash payload and its `otp_data`.
4. Trigger the payload.  In-payload order is strictly:
   `0x16 write -> check return -> 0x17 enable -> check return -> 0x101 confirm ->
   flash resigned (sboot last) -> INFORM3 -> reset`.
5. The device resets; BL0 now reads the fused KEY2, verifies the resigned
   `fld.bin`, and boots the resigned `sboot.bin` (LK) into Download Mode.

## 3. Post-reboot verification

1. Device re-enumerates as `04e8:685d` (resigned LK serving Download Mode).
2. Read back the critical sectors and confirm they match the **resigned**
   images (FNV-32 probes as in §45), not the stock hashes:
   `fld.bin` (LUN 1), `ldfw.img` (LUN 4), `sboot.bin` (LUN 0 `0x14000`).
3. Confirm the device no longer boots stock (`fld.bin`/`sboot.bin` hashes differ
   from stock by design).

---

## 4. Failure modes and recovery

| # | Point | Symptom | Outcome | Recovery |
|:---:|:---|:---|:---|:---|
| 1 | `0x16` write fails (SMC returns non-zero) | abort before flash | KEY2 not written | reboot → stock BL still valid |
| 2 | `0x17` enable fails | abort before flash | KEY2 written but not enabled | reboot → stock BL still valid (use-key bit unset) |
| 3 | `0x101` confirm shows unchanged state | halt before flash | fuse did not take | reboot → stock BL still valid |
| 4 | flash fails **after** a confirmed fuse | payload abort / stall | key enabled, stock BL still installed | **BRICK** (BL0 rejects stock `fld.bin`) |
| 5 | reboot rejects resigned `fld.bin` (sig/key mismatch) | no Download Mode | BL0 halts | **BRICK** — EUB only recovers if KEY2 itself is correct (audit §5) |

**The single point of no return is #4/#5**: a confirmed fuse followed by a
failed or rejected flash.  Everything before the `0x101` confirm is recoverable
via a plain reboot to the still-valid stock BL.

---

## 5. Absolute prohibitions

- Do **not** reboot between fuse and flash (guaranteed brick: stock BL under a fused key).
- Do **not** flash the resigned set before the fuse (guaranteed brick: resigned BL under an unfused ROM).
- Do **not** use the repository test key for the real fuse.
- Do **not** clear PARAM item 4 (`clearflag`) before a fuse.
- Do **not** run this on a device that is not confirmed unfused.

---

## 6. Open items before this can be executed

1. **`0x101` confirm semantics** — the unfused baseline read returns `0`; the
   exact encoding of the "KEY2 in use" state needs to be pinned (read-probe
   result §8 of the audit).  The runbook's gate is "state changed vs. baseline,"
   which is safe regardless of polarity.
2. **Combined payload implementation** — a draft exists at
   `tools/payloads/payload_fuseflash.S` (key-free: `otp_data` is host-staged at
   `0xE0002000`, status at `0xE0003000`).  Design decisions to review before use:
   - `0x101` confirm read is recorded but **not** gating (polarity unverified);
     gating is on the `0x16`/`0x17` return codes only.
   - abort paths reset (safe pre-confirm, unrecoverable post-confirm).
   This still needs operator review and has never run on hardware.
3. **Fresh-key resigning toolchain** — confirm the signing pipeline reproduces
   the audit's `cs.py` triangle for the new key before any hardware step.

---

## 7. Authority

This document does **not** authorize the fuse.  The fuse remains **STRICTLY
PROHIBITED** until: the operator reviews and approves this runbook, a fresh
keyset is generated and offline-verified, the combined payload is built and
reviewed, and the operator issues an explicit go-ahead for the single-session
sequence.
