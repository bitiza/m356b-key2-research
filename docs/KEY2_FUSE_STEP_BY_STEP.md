# Secure Boot KEY2 fuse — reusable step-by-step procedure

**Status**: retrospective, written after the M35 attempt bricked its device.
**Audience**: the same operator, on a *different* device, after the go/no-go
checklist below is satisfied.
**Scope**: Exynos Download Mode → EL1 code execution → OTP KEY2 fuse +
matching re-signed boot chain, in one session.

> The fuse is irreversible. This document does not make it safe. It records
> the order that actually worked mechanically, and the places where the M35
> run was under-instrumented. Read §11 before touching a new device.

---

## 0. The one-paragraph mental model

The device boots `BL0 (ROM) → fld.bin (ST1, LUN 1) → sboot.bin/LK (ST2, LUN 0)`.
`BL0` verifies `fld.bin` against the fused **KEY2** (a 32-byte HMAC key).
Fusing KEY2 and flashing a boot chain re-signed with the new key are mutually
dependent:

- re-signed chain without the fuse → `BL0` rejects it (brick),
- fuse without the re-signed chain → `BL0` rejects the stock chain (brick).

They must happen in **one LOKE session with no reboot between them**. There is
no atomic commit; the only protection is that the payload validates
everything it can *before* the first irreversible SMC, and that the host can
still observe the device afterwards. On M35 the second half of that sentence
failed: after the fuse, a halt is indistinguishable from a brick, and the
device did not come back.

---

## 1. Go/no-go checklist (kill criteria)

Do not start unless every box is true. A "no" is a reason to stop, not a
reason to try harder.

- [ ] You own the device and can afford to lose it completely.
- [ ] You have a **recovery path** you have actually tested on *this* device
      (EUB/test-point procedure, or a known-good full dump plus a proven way
      to reach Download Mode again). If the only path is "hope Download Mode
      survives", you have no recovery path.
- [ ] You have a *second* identical device if possible — one to learn on, one
      to spend.
- [ ] Stock firmware of the **exact installed build** is archived locally
      (never commit it).
- [ ] The installed OS is not a build you are unwilling to run (do not flash
      a newer Android major just to get a bootloader).
- [ ] The exploit chain is proven on this device: arbitrary read/write, EL1
      payload execution, and a payload-triggered reset.
- [ ] The fuse payload has been **executed at least once with a deliberately
      invalid table** and returned the expected abort marker (see §7).
- [ ] You can keep the device powered and USB-connected for the whole run.
- [ ] You have read §10 (post-run decision tree) and accept that a halt is
      unobservable.

If any of the last four is false, stop. That is exactly the state M35 was in
for Attempts 1–3.

---

## 1a. Choosing the next test device

A mainboard/phone purchase is a research decision, not just a repair. Criteria,
in order:

1. **Complete device, not a bare board.** A board alone needs a chassis,
   battery, display, buttons and USB to be testable. A used complete unit is
   usually cheaper and always more useful. (A bare board only makes sense if
   you already have a second shell and a known-good set of peripherals.)
2. **Known, exploitable build.** Ask the seller for the installed build before
   paying. Prefer the build the chain was proven on (`M356BXXU8DZE3` on this
   model). A newer security patch may have closed the vulnerability, and an
   Android 17 build (`…EZJ2`) is out of scope by policy.
3. **Exact SoC/variant.** `SM-M356B`, Exynos 1380 (`s5e8835`). Do not accept a
   different regional/variant board.
4. **Not FRP/Knox/account locked.** A board or phone with a Google/Samsung
   account still attached cannot be set up. Check before buying.
5. **A recovery path you can actually use.** If EUB test points are known for
   the model, that is a real advantage. If the only path is "Download Mode
   survives", you have no recovery path.
6. **Two units if possible.** One to validate transport/staging/payload on, one
   to spend on the fuse. The M35 unaligned-store defect would have been found
   on the first unit.

### Unlocked bootloader is not brick insurance

An OEM-unlocked bootloader is useful — it lets you flash custom images and
stock firmware via Odin, and avoids some Knox friction — but it does **not**
disable `BL0` verification and does **not** make a bad trust chain
recoverable. Download Mode lives in `sboot`/LK; if `BL0` rejects the chain,
there is no Download Mode to unlock into. The only real safety is a second
unit plus a physical recovery path.

### Do not buy a "downgrade" problem

If a replacement board ships on a newer build than the one the chain was
proven on, keep it as-is. Do not attempt a downgrade to an older Android
major: anti-rollback and the newer bootloader can turn a working phone into
another brick.

---

## 2. Phase 1 — Recon (read-only)

Goal: know the boot chain and the flash geometry without writing anything.

1. Identify SoC and boot stages from firmware, not from the model name.
   Confirm which stage `BL0` verifies and which key slot it uses.
2. Extract the partition table (`PIT`) and record, per partition:
   name, LUN, start block, size. Derive `sector = start × 8`; sizes are in
   bytes, not sectors.
3. Identify the OTP selectors: the SMC conduit (`x0` = service id), the
   **write** selector, the **enable/use** selector, and the **read**
   selectors. Write down their return convention (`x0 == 0` = success).
4. Verify the read selectors return "unfused" on the live device *before*
   trusting any of them. A read selector whose polarity is unverified is not
   evidence — treat it as informational only.
5. Record the exact addresses you will need: context-restore frame, MMU
   disable, block read/write, parameter set, reset, and the download-mode
   reply pointer.

Deliverable: a one-page table of addresses/selectors/geometry. No guessing;
every entry traceable to disassembly or a hardware read.

---

## 3. Phase 2 — Primitives (still non-destructive)

Prove each primitive independently, and in this order:

1. **Arbitrary read** of a known-value region.
2. **Arbitrary write**, with a read-back in the *same* session.
3. **EL1 execution**: a payload that writes a magic value and resets. Confirm
   the magic appears in the mailbox on the next session.
4. **Block I/O**: `blk_bread`/`blk_bwrite` byte-exact on a *scratch* region,
   including a multi-chunk write of non-identical data (repeating patterns can
   hide a broken chunk loop).
5. **Reset**: a payload-triggered reset that returns the device to Download
   Mode.

Do not proceed until 3 and 5 both work. The whole plan depends on "payload
runs" and "reset returns to Download Mode".

---

## 4. Phase 3 — Staging

The fuse path stages three things: a flash table, the image bundle, and
`otp_data` (key + padding + length + CRC). Plus a small context frame and the
payload.

Rules that were learned the hard way:

- **Stage with as few large transfers as possible.** Each `write_mem` on this
  platform is a fixed-size "big transfer"; extra ones widen the failure
  surface. Fold `otp_data` into the same blob as the context + payload (one
  transfer), instead of a separate write.
- **Length matters more than content.** A marker payload and the fuse payload
  staged with identical table, identical blob length, and identical addresses
  is the only way to isolate staging from payload. Keep the blob length fixed
  between the two tests.
- **Read back before arming.** Stage the blob, do *not* arm, read the payload
  region and `otp_data` back in the same session, and compare byte-for-byte.
  This separates "bytes corrupted" from "bytes correct but not executed".

Staging is verified when: the read-back matches exactly, and a marker payload
through the *same* staging function produces its magic value.

---

## 5. Phase 4 — Payload hardening (mandatory)

Write the payload in assembly and audit it as hostile code.

### 5.1 Alignment

- On AArch64, an unaligned 64-bit load/store raises an alignment fault in
  some EL1/MMU-off contexts. **Prefer 32-bit stores** when clearing words.
- Before every rebuild, check all 64-bit `ldr`/`str` with an offset:
  `offset % 8 == 0`. This single defect (an 8-byte store at `base+0x14`)
  silently zeroed the entire status mailbox and made three runs look like
  "staging is broken".
- Never "clear four words" with a store that writes past the region you
  meant to clear.

### 5.2 Status mailbox

- First instruction sequence: clear marker/return words, then write a
  progress marker (`0x100`), so a partially-run payload is distinguishable
  from one that never ran.
- Write distinct markers per stage: pre-flight start, each pre-flight check,
  before fuse, after fuse, after each flash write, before reset.
- Record the *reason code* for every abort.

### 5.3 Failure policy

| failure class | action |
|---|---|
| pre-flight (bad magic, bad count, hash mismatch, bad padding, entry out of bounds) | reset (safe; device re-enumerates) |
| any failure after the fuse SMC (`0x16`/`0x17`) | **halt** (do not reset) |
| each flash write failure | **halt** |
| success | reset |

The halt is deliberate: resetting after a partial fuse/flash would hand the
device to a `BL0` that rejects both the stock and the re-signed chain. But a
halt is *unobservable* from the host — see §11 for the fix.

### 5.4 Pre-flight order

1. table magic and entry count
2. bundle hash (FNV or stronger) over the staged range
3. `otp_data` length, key length, CRC, padding all zero
4. every destination entry within its partition bounds
5. rebuild-time check: `HMAC(KEY2, st1_pub[:136])[:32] == fld.bin` footer
   HMAC (this catches a mismatched key/bundle without touching hardware)

Only after all five pass does the payload execute the fuse selector.

### 5.5 Payload acceptance test (non-fusing)

Run the payload through the *separate* loader path (`run_loader`) with the
table zeroed. Expect the abort marker + `reason=1` (magic). Then run it
through the real combined staging path with an invalid table. Both must PASS.
This is the single most valuable test in the procedure: it proves execution
independently of staging and independently of the bundle.

---

## 6. Phase 5 — Key pipeline and bundle

1. Generate a **fresh** keyset (KEY2 + signing keys). Never reuse public or
   test keys. Keep it outside the repo, `0700`.
2. Re-sign the ST1 image (`fld.bin`) so its footer carries the new ST2 public
   keys and the HMAC computed with the new KEY2.
3. Re-sign every ST2 image (`sboot.bin`, `ldfw`, `tzsw`, `tzar`, `harx`,
   `keystorage`, `uh`, `vbmeta`). Unsigned data partitions are copied
   unchanged.
4. Independently verify: every signature, and the
   `HMAC(KEY2, st1_pub[:136])[:32]` → `fld.bin` relation. Close the triangle
   mathematically; do not eyeball it.
5. Build `otp_data`: key (`0x20`), zero padding, key length, CRC32 of the key,
   reserved zeros.
6. Define the write order. Put the last-verified image last (on M35,
   `sboot.bin` last) so a failure leaves the most recoverable prefix.
7. Never print or commit key bytes, CRCs, or hashes. The host may compute
   them; the log must not.

---

## 7. Phase 6 — Validation matrix (all non-fusing)

Run in this order, stopping at the first failure:

| # | test | expected |
|---|---|---|
| 1 | OTP read selectors | "unfused" |
| 2 | read/write primitive | byte-exact |
| 3 | marker payload via staging | magic present |
| 4 | fused blob staged, **not armed**, read back | payload + otp byte-exact |
| 5 | fuse payload via `run_loader`, table zeroed | `marker=0x1ff`, `reason=1` |
| 6 | `--selftest` (invalid table, no bundle) | `0x1ff/1` |
| 7 | `--selftest-large` (real bundle, invalid table) | `0x1ff/1` |
| 8 | dry-run of the real driver | no device contact, bundle verified |

Only 1–8 green justifies the irreversible run. Note that 5 is what caught the
M35 defect; skipping it cost two attempts.

---

## 8. Phase 7 — The irreversible run

Preconditions: §7 fully green, device in Download Mode, stable power.

1. Open exactly one session.
2. Stage table + bundle + otp + payload.
3. Verify the write cursor and transfer count match the rehearsed run.
4. Arm the payload.
5. The payload runs pre-flight; on failure it resets and the host sees the
   abort in the immediate status read.
6. On success it writes OTP, flushes caches, flashes the bundle in the
   rehearsed order, then resets.
7. Host attempts the immediate status read. **No reboot between fuse and
   flash, ever.**

Record, before arming: staged byte count, chunk count, write order, and
"pre-flight validated locally". Do **not** record key CRC/hash.

---

## 9. Phase 8 — Post-run decision tree

Let `E` = device re-enumerates within ~60 s of the run.

```
E and status = abort (0x1ff)            -> nothing fused; fix and retry
E and status = fuse error (0x16/0x17)   -> payload halted? (should not reset)
E and status = flash error              -> partial write; treat as unsafe
E and status = success                  -> fused + flashed; read OTP, verify, reboot
not E, device still enumerates later     -> payload halted or BL0 is slow
not E and no USB after power cycle       -> unrecoverable brick (M35 outcome)
```

If it re-enumerates in Download Mode after a power cycle: read the OTP
selectors, compare partition hashes against the re-signed bundle, then and
only then attempt a boot.

If it boots MTP/Android: success.

If it is black with no USB: §10.

---

## 10. Phase 9 — Recovery attempts (after a no-USB outcome)

These cannot undo a fuse; they only test for a surviving low-level path.

1. Wall charger 30+ minutes (not a PC port).
2. Power + Volume Down ~20 s, then Power alone.
3. Power + Volume Up + Volume Down ~20–30 s.
4. Different cable, different (rear) USB port, watch `dmesg -w`.
5. Look for any `04e8:*`, `1234:*` (EUB), or unknown device.

EUB via test points is the last theoretical option. It does not restore a
bootable stock chain once KEY2 is fused; it only gives you a ROM-level
interface.

Ranked failure hypotheses and the full physical recovery plan (UART, EUB,
ISP/UFS raw programming, mainboard) are in
`docs/M35_BRICK_RECOVERY_PLAN.md`.

---

## 11. M35 retrospective — what actually happened

| attempt | what was believed | what was true |
|---|---|---|
| 1–2 | staging/transfer count broken | payload faulted at an unaligned 64-bit store before writing its marker |
| 3 | staging suspect | staging proven byte-exact; marker payload passed, fuse payload did not |
| 3 (fix) | — | unaligned store removed; payload executed, `--selftest` and `--selftest-large` passed |
| 4 (real) | ready | payload executed; device never re-enumerated; power cycle → no power, no USB, no Download Mode |

The mechanical chain was sound by Attempt 4. The remaining risk was always the
two irreducible unknowns: whether `0x16`/`0x17` actually wrote OTP, and whether
`BL0` accepts the re-signed `fld.bin`. The outcome (dead device) is consistent
with either a post-fuse halt or a `BL0` rejection, and **cannot be
distinguished** because the status mailbox requires a live LOKE session.

That indistinguishability is the main design flaw, not any single address or
byte.

---

## 12. Changes for the next device (prioritised)

### P0 — make post-fuse state observable

Do not let the payload end in `reset` or in an infinite halt. Instead:

- After a successful fuse + flash, **return to the download-mode loop**
  (or a minimal USB-responder stub) instead of resetting. Let the host open a
  new session, read the status mailbox, the OTP selectors, and partition
  hashes, and only then command a reboot.
- On a post-fuse failure, do the same: return to the download loop with a
  failure marker, rather than halting silently. If returning to LOKE is not
  possible, keep a **progress ring buffer in RAM** and have the host read it
  from the next session — but you need the next session to exist, which is
  the whole problem. Prefer re-entering download mode.
- If neither is achievable, accept that a post-fuse failure is a brick and
  budget for it explicitly.

### P0 — test the exact payload, not just a marker

Always run the real fuse payload with an invalid table (both small and
large-bundle variants) before the real run. This alone would have caught the
M35 defect on day one.

### P1 — static alignment audit in CI

Add a check that fails the build if any 64-bit `ldr`/`str` uses an offset not
divisible by 8, and prefer 32-bit stores in prologues. Add a unit test that
asserts the status-clearing sequence writes exactly the intended bytes.

### P1 — verify written flash, not just staged RAM

After each `blk_bwrite`, read the sector back (`blk_bread`) and compare before
proceeding. This turns "flash may have failed" into a known state *before* the
fuse, if you choose flash-before-fuse ordering (see below).

### P1 — choose and justify the ordering explicitly

Both orders are non-atomic, but they fail differently:

- fuse → flash: failure leaves fused + stock (definitely unbootable);
- flash → fuse: failure leaves re-signed + unfused (definitely unbootable).

Flash-first lets you read back and verify the written partitions *before*
spending the fuse, which removes one unknown. On M35 the order was fuse-first.
Evaluate flash-first next time, and record the decision.

### P1 — pre-map a recovery path

Map EUB/test points and prove the device can be reached at ROM level *before*
fusing. If that is impossible, write it down as "no recovery" and adjust the
go/no-go.

### P2 — second identical device

Use one unit to validate the transport, staging shape, and payload behaviour;
spend the other on the real fuse. The M35 defect would have been found on the
first unit.

### P2 — treat unverified read selectors as unknown

Do not rely on a read selector whose post-fuse polarity has not been
observed. Read it before and after a fuse on a sacrificial unit if possible;
otherwise mark it explicitly unknown in the decision tree.

---

## 13. Quick command checklist (adapt names per device)

```sh
# non-destructive
python3 -m pytest tools/ -q                       # host-side invariants
lsusb | grep -E '04e8|1234'                       # session present
python3 tools/<driver>.py --dry-run ...           # bundle verified offline
python3 tools/<driver>.py --selftest ...          # small, invalid table
python3 tools/<driver>.py --selftest-large ...    # real bundle, invalid table

# only if all of the above pass, and only with explicit authorization
python3 tools/<driver>.py --irreversible ...
```

---

## 14. Evidence: capture vs never capture

**Capture**: chunk count, staged byte count, write order, selector return
codes, status markers/reason codes, `dmesg` timeline, per-phase PASS/FAIL.

**Never capture**: key bytes, key CRC, HMAC values, bundle hashes tied to the
key, or firmware. Redact them even in private notes — the M35 log accidentally
leaked a key CRC during commit and had to be amended and force-pushed.

---

## 15. Bottom line

The procedure above is mechanically sound and was executed end-to-end on M35.
What it could not do is *observe* the device after the irreversible step. On
the next device, spend the effort up front on P0: make the payload return to
Download Mode instead of dying quietly, and validate the real payload with an
invalid table before spending the fuse.
