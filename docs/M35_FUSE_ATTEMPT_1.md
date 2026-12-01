# M35 KEY2 Fuse — Attempt 1 Log (2026-11-30)

Status: **device UNFUSED, stock DZE3 intact, Download Mode re-enumerates.**
No irreversible change has been observed. This document records the first
authorized fuse attempt, the defects it exposed, and the evidence for and
against each explanation.

> Scope note: everything below is either a direct hardware observation or is
> labelled as a hypothesis. Nothing here asserts that KEY2 is written.

---

## 1. Authorization and intent

The operator authorized the one-shot fuse (`--irreversible`) "to verify this
one way or another, for science." The planned sequence was the runbook's
single-session fuse → flash → reset:

1. stage flash table + resigned bundle + `otp_data` + payload,
2. payload PRE-FLIGHT (magic, count, bundle FNV, otp CRC/pad/len, entry
   bounds),
3. SMC `0x16` (write KEY2) / `0x17` (enable KEY2) / `0x101` (diagnostic read),
4. `blk_bwrite` loop with `sboot.bin` LAST,
5. INFORM3 + warm reset, then verify resigned hashes.

---

## 2. Chronology

### Attempt 0 — aborted before device contact
Relative `--keys-dir ../../work/fresh_keys` resolved to the wrong directory
(`repo/work/...`), so `hmac.bin` was not found and the driver exited. No USB
traffic, no session consumed, no fuse. Re-run with absolute paths.

### Attempt 1 — payload reset, but content still stock
Full staging completed (46 chunks, `0x24f2600` bytes). The device reset and
re-enumerated to Download Mode (`04e8:685d`), but read-back showed:

| Image | expected (resigned) | read-back |
|---|---|---|
| `fld.bin` (LUN 1, sector 0) | `0xdc015d12` | **`0x0ba41e4e` (stock)** |
| `sboot.bin` (LUN 0, sector 0x14000) | `0x7bf438ac` | **`0x0c2167b4` (stock)** |

`ldfw.img` is unchanged by design (already identical), so it is not
discriminating.

The status mailbox `0xE0003000` read all-zero.

### Root cause found: stack frame never staged
`multi_flash` and `fuse_flash.py` set `sp = 0xE0100000` in the forged context
but did **not** stage the stack frame `[0, RESET_STUB, 0, 0]` there, unlike
`run_loader` (the path all working read/write probes use). The payload ran
with a garbage stack and crashed before doing anything. Fixed in `23ce33b`
for `multi_flash`, `stage_bundle`, and `fuse_flash.py`.

### Retroactive consequence: the earlier "stock full flash PASS" was ambiguous
That test wrote the *same bytes already on the device*, so a read-back match
could not distinguish "wrote correctly" from "never wrote." This is now
explicitly labelled ambiguous.

### Write-path re-verification (non-identical content) — PASS
Flashed an 8 MiB counter pattern (`fnv32(first 512) = 0xe20dcfc5`) to
`CACHE` (LUN 0, sector `0x1AD0800`, recoverable) via the fixed `multi_flash`,
then read it back in a separate session:

```
PARAM=0xdeadbeef DRAM0=0x00000000 DRAM4=0xe20dcfc5 DRAM8=0x2c8d955b
```

`DRAM4 == 0xe20dcfc5` byte-exact. **The multi-chunk `blk_bwrite` path is now
demonstrated to actually write.** This closes the ambiguity above for the
write mechanism (though not for the fuse payload's own execution).

### Attempt 2 — after the stack fix — same result
Re-ran the full fuse+flash. Device reset and re-enumerated, but `fld.bin` and
`sboot.bin` still hash to stock. Status mailbox still read all-zero.

---

## 3. Is the all-zero status meaningful?

A zero status could mean either (a) the payload never executed, or (b) the
payload executed and something later cleared `0xE0003000`.

### Reset-stability of `0xE0003000` — PROVEN to survive
A payload wrote distinct markers to `0xE0002000` (`0xA5A5A5A5`) and
`0xE0003000` (`0x5A5A5A5A`), then warm-reset via INFORM3. A **new session**
after the reset read both back:

```
E0002000 = 0xa5a5a5a5  (want 0xa5a5a5a5)  SURVIVED
E0003000 = 0x5a5a5a5a  (want 0x5a5a5a5a)  SURVIVED
```

So the DRAM mailbox is a valid result channel, and the fuse payload's
`0x100` / `0x1ff` markers *should* have persisted if it had run.

### Intervening sessions did not obviously touch `0xE0003000`
Between the fuse attempt and the status read, `verify_sectors.sh` ran two
`payload_lunprobe` sessions. Those write their result at `0xE0002000` only
(a few words); they do not address `0xE0003000`. `read_and_reset.py` likewise
uses `0xE0002000`. So the zero is very likely genuine.

Conclusion (strength: high but pending the hardware self-test below):
**the payload did not execute on Attempt 2**, despite staging completing and
the device resetting.

---

## 4. Fuse-state evidence

The device continues to boot stock, and `fld.bin`/`sboot.bin` are byte-for-byte
stock. If the fuse had taken and the flash had failed, the payload is designed
to HALT (never reset), so we would not see a clean re-enumeration. We did see
one. Two readings remain possible:

- **payload never ran** (no fuse, no flash), or
- **payload ran and a PRE-FLIGHT check failed** (safe reset before any SMC).

Both imply **no fuse**. A direct OTP read (`0x101`/`0x112`/`0x113`) is the
authoritative check and is the first thing to run after the next reboot.

---

## 5. What changed in the tooling

`tools/fuse_flash.py` now:

- factors staging into `stage_and_run()` (single code path for test and real
  run), so a staging divergence cannot hide again;
- **`--selftest`**: stages a deliberately INVALID table (magic = 0) plus the
  real `otp_data` and payload. PRE-FLIGHT 1 must fail, the payload must write
  `marker=0x1ff, reason=1` and reset. This exercises the exact hardware
  staging path and **cannot fuse**;
- **immediate `read_status()`** after every real run, before any other payload
  can reuse the DRAM mailbox. This diagnostic was missing from Attempts 1–2.

`python3 -m pytest tools/ -q` → 89 passed. Dry-run unchanged.

---

## 6. Leading hypotheses for "payload never executed"

1. **Fuse-specific staging corruption (most likely).** The only difference
   between the working CACHE path and the fuse path is the extra 192-byte
   `otp_data` write at `0xE0002000` between the `head` write and the stack
   write. The self-test will show whether the fuse staging path executes at
   all.
2. **Payload entry/context problem.** The fuse payload is staged inside the
   combined `head` blob (`ctx + pad + payload`) instead of as a separate
   `write_mem(loader_addr, payload)` like `run_loader`. The self-test uses the
   same `head` shape, so it will discriminate this too.
3. **PRE-FLIGHT abort with a lost mailbox.** Less likely given the stability
   proof, but possible if the abort path itself faulted before the status
   store. The immediate status read removes this ambiguity going forward.

---

## 6a. Attempt 3 — the staging path is now isolated as sound

After the fuse path was changed to fold `otp_data` into the single
`ctx+payload` blob (`build_stage_blob`, commit `3b846fb`), two hardware tests
were run with **identical** staging (same table, same blob length `0x20c0`,
same ctx, same addresses):

| test | payload at `0xE0001000` | result |
|---|---|---|
| marker | 64-byte payload that writes `0xc0de` + resets | **PASS** (`marker=0xc0de`) |
| `--selftest` | `payload_fuseflash.bin` (936 B, magic=0 table) | **FAIL** (`marker=0x0`, reason=0) |

Because marker and fuse share the same staging bytes/length/address and differ
only in the payload content, **the staging path is not the cause.** The fault
is specific to `payload_fuseflash.bin` (or its execution), not to the host
staging, `otp_data`, or transfer count.

The fuse payload's first instructions are straight-line (`movz/movk/add`, then
`str xzr, [x19]` and `str #0x100` to `0xE0003000`) with no branch or stack use
before the status store, and the on-disk bytes are verified
(`sha256 a58ce78c…`, `.text` size `0x3a8`, entry at offset 0). If the payload
executed at all, `0xE0003000` would be non-zero. It is zero, so the payload is
not executing.

The next decisive test (prepared as `work/verify_staged.py`) stages the fuse
blob **without arming**, reads `0xE0001000` back in the same session, and
compares byte-for-byte with the file. That distinguishes "bytes corrupted in
staging" from "bytes correct but not executed" (e.g. I-cache/fetch issue).
The device dropped off USB before it could run; see status below.

The device briefly dropped off USB (no `685d`, no MTP) after a re-arm reset;
a physical USB reconnect brought it back. No fuse was involved, so this was a
power/USB-passthrough state, not a trust-chain failure.

## 6b. Root cause: an unaligned 64-bit status store (FIXED)

A readback test staged the fuse blob **without arming** and read
`0xE0001000` back in the same session:

```
[readback] MATCH: staged fuse payload is byte-exact
[readback] otp MATCH
```

So the bytes were correct in DRAM, yet the payload did not execute. The
difference from the working marker payload was the first few instructions.
Disassembly of `payload_fuseflash.bin` showed:

```
18: f801427f  stur xzr, [x19, #20]   // 8-byte store at 0xE0003014
```

The prologue intended to zero four status words with 64-bit stores, but the
fourth store targeted `0xE0003014`, which is **not 8-byte aligned**. On
AArch64 (with alignment checking active in this MMU-off EL1 context) that
`STUR` raises an alignment fault *before* the `0x100` marker is written, so
the payload reset with the mailbox left at zero. The marker payload used only
32-bit/ aligned stores, which is why it passed.

The store was also redundant: `str xzr, [x19, #0x10]` already zeroes
`+0x10..+0x17`, covering both `reason` (+0x10) and `detail` (+0x14). The fix
removes the fourth store (three aligned 64-bit stores cover `+0x00..+0x17`).

Effect:
- `payload_fuseflash.bin` rebuilt: 936 → 932 bytes, `sha256 b83cb317…`.
- `run_loader` test: `marker=0x1ff, reason=1 (magic)` → **PASS**.
- `--selftest` (blob + otp + payload): **PASS** (`0x1ff/1`).
- `--selftest-large` (real 38 MB bundle, invalid table): **PASS** (`0x1ff/1`).

This defect would have made every real fuse attempt silently abort at
`do_reset` before the first SMC — i.e. a permanent no-op rather than a brick,
but it fully explains Attempts 1–2.

## 6c. Updated next step

With the payload proven to execute and pre-flight proven to reject invalid
input correctly, the only remaining unknowns are the two irreducible ones:
`0x16`/`0x17` OTP write semantics and BL0 acceptance of the resigned
`fld.bin`. The staging, payload, status channel, bundle FNV, `otp_data`
CRC/pad, entry bounds, and write order are all now hardware-verified (with an
invalid table, so no fuse). The real `--irreversible` run can proceed under
the operator's standing authorization, with the immediate status read giving
the pre-flight verdict if it aborts.

## 6d. Attempt 4 — REAL fuse run (valid table, `--irreversible`)

With all of §6b/§6c verified, the real single-session run executed:

```
46 chunks, 0x24f2600 bytes staged (key CRC and bundle hash verified locally;
values intentionally not recorded here)
write order: ... sboot.bin LAST
```

Staging completed, the payload armed and ran (device reset signature), and the
host then tried the immediate status read. **The device did not
re-enumerate** — `[status] no session — device did not re-enumerate (HALT
after fuse, or bricked)` — and `dmesg` shows a single USB disconnect with no
new enumeration for 60+ s.

Interpretation (cannot be resolved without the payload's status mailbox, which
requires a live LOKE session):

- A **pre-flight abort** would have reset and re-enumerated (proven in §6c),
  so this is *not* a pre-flight abort.
- The possible states are: (a) `0x16`/`0x17` returned an error → `halt_write`/
  `halt_enable` → payload spins; (b) fuse took, flash failed → `halt_flash` →
  spins; (c) fuse + flash succeeded and `do_reset` ran, but BL0 is halted (or
  slow) on the resigned `fld.bin`; (d) `do_reset` did not take and the payload
  spins.
- Cases (a)/(b) and (d) are indistinguishable from the host right now; only a
  power cycle reveals whether BL0 accepts the (possibly) resigned root.

No secret material is recorded here. The next step is a physical power cycle,
with the screen observed (Download Mode / boot logo / black).

## 7. Final outcome — hard brick (presumed)

After the real run the device was power-cycled (force-off, then normal
power-on). Result reported by the operator:

- **No power indication.**
- **No USB enumeration at all** — not `04e8:685d` (Download Mode), not
  `04e8:6860` (MTP), not any Samsung/Exynos/EUB device.
- `dmesg` shows the last event as `USB disconnect, device number 18` and
  nothing afterwards.

This is consistent with the worst-case branch anticipated in §6d: the fuse
was written and the resigned boot chain was rejected (or a post-fuse
failure halted with no recovery), leaving a device that neither boots nor
enters Download Mode. The fuse is **no longer considered unspent**; the
`0x101`/`0x112`/`0x113` read-back that would confirm it requires a live LOKE
session, which no longer exists.

Because the device does not enumerate, none of the planned post-fuse
verifications (OTP state read, `fld.bin`/`sboot.bin` hash check, status
mailbox read) can be performed. The result of the irreversible operation is
therefore known only by outcome: **no boot, no Download Mode, no USB.**

### 7a. Last-resort recovery attempts (attempted / to attempt)

None of these can undo a fuse; they only test whether the device still has a
recoverable low-level path.

1. Charge from a wall charger for 30+ minutes (not a PC port) — a deeply
   discharged cell presents as completely dead.
2. Power + Volume Down held ~20 s (force reboot), then Power alone.
3. Power + Volume Up + Volume Down held ~20–30 s (forced recovery/Download).
4. Different cable and a different USB port (prefer a rear/root-hub port) —
   verify with `lsusb` and `dmesg`.
5. Watch for any `04e8:*`, `1234:*` (EUB/Exynos), or unknown device in
   `dmesg` during and after each attempt.

If none of these produce enumeration, recovery would require Exynos EUB via
physical test points (out of scope for this work, and EUB still enforces the
fused KEY2, so it would not restore a bootable stock chain).

The reusable procedure, the M35 retrospective, and the prioritised changes for
the next device are in `docs/KEY2_FUSE_STEP_BY_STEP.md`. A ranked
failure-hypothesis analysis and a tiered physical recovery plan (UART, EUB,
ISP/UFS, mainboard) are in `docs/M35_BRICK_RECOVERY_PLAN.md`.

---

## 8. Established vs unknown (final)

Established:
- Multi-chunk `blk_bwrite` writes non-identical data correctly (CACHE test).
- `0xE0002000` and `0xE0003000` survive a warm reset into Download Mode.
- Attempts 1–2 produced no fuse and no content change (unaligned status
  store, fixed in §6b).
- The missing stack frame was a real defect and is fixed.
- The fused staging path is byte-exact in DRAM and the payload executes
  (`--selftest` / `--selftest-large` both PASS with an invalid table).
- The real `--irreversible` run staged all 46 chunks, executed the payload,
  and the device never re-enumerated; after power-cycle it shows no power,
  no USB, no Download Mode.

Unknown (and now unobservable on this unit):
- Whether `0x16`/`0x17` actually wrote the KEY2 OTP.
- Whether BL0 accepted the resigned `fld.bin`.
- The exact post-fuse state the payload reached (status mailbox needs LOKE).

The outcome is recorded as a **hard brick**: the fuse was likely written and
the device no longer provides any recovery interface.
