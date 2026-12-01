# M35 brick — failure hypotheses and recovery plan

**Status**: the device (SM-M356B, `s5e8835`) is dark: no power indication, no
USB enumeration, no Download Mode, no response to force-off / force-download
key combinations. This document records what can and cannot be inferred, ranks
the failure hypotheses, and lays out recovery tiers in order of cost.

No secret material is recorded here.

---

## 1. Correcting one assumption

It is tempting to say "we know it fused, so the binaries must be wrong." We do
**not** know it fused. Nothing was read after the run: the status mailbox
requires a live LOKE session, and no session ever came back.

What we actually know:

- The run staged all 46 chunks and the payload executed (device left the LOKE
  session exactly as it does when a payload takes over).
- `0x16` and `0x17` must have returned `0` in `w0`, because any non-zero return
  branches to `halt_write`/`halt_enable`, which spins **before** the flash
  loop. A spin there would leave the stock chain intact, and a power cycle
  would have booted the stock phone. It did not.
- Therefore the payload got past both fuse SMCs and into the flash loop, and
  the device is now in a state where `BL0` cannot produce a bootable chain.

That last statement is the only firm conclusion. It admits several distinct
causes, and only one of them is "the binaries are wrong."

---

## 2. State space consistent with "dark after power cycle"

Let `F` = OTP actually holds the intended KEY2; `K` = the fused key (if any)
matches the key used to HMAC `fld.bin`; `W` = all boot-chain writes landed.

| # | F | K | W | result on next boot |
|---|---|---|---|---|
| A | yes | yes | yes | `BL0` accepts the re-signed chain → should boot; not observed |
| B | yes | no | yes | `BL0` computes a different HMAC → rejects `fld.bin` → dead |
| C | yes | – | no (partial) | mixed stock/re-signed chain → rejects → dead |
| D | no | – | yes | stock KEY2 vs re-signed `fld.bin` → rejects → dead |
| E | yes | yes | yes but `BL0` needs more than we replaced | rejects → dead |

Only A would have produced a booting phone, and A did not happen. So at least
one of: the fuse did not take the intended key, the key does not match the
binaries, the writes are incomplete, or `BL0` verifies something we did not
replace.

Note that D is fully consistent with the symptoms **and requires no bug in the
binaries at all**: if `0x16`/`0x17` returned 0 but did nothing on this SoC, then
the flash wrote a correctly re-signed chain that the stock key necessarily
rejects. This is the "cheapest" explanation and the one the evidence least
rules out.

---

## 3. Ranked hypotheses

Ordered by (plausibility × how little evidence we have against them), not by
severity.

### H1 — `0x16`/`0x17` are not the fuse selectors on `s5e8835` (no-op)

The selectors were **inferred** from the reference payload for `s5e8825` /
`s5e9925` ("the next OTP operations after `0x15`"). `s5e8835` LK uses selectors
up to `0x113`, so the numbering is not obviously shared. If the SMC router
treats unknown selectors as success/no-op, the payload proceeds, flashes a
re-signed chain, and bricks an *unfused* device. Every symptom fits.

- Falsified if: an ISP dump shows an all-stock chain (then flash never ran), or
  a raw stock rewrite boots the phone.
- Next-device fix: prove the selector on a sacrificial unit by fusing and then
  reading the OTP back in the **same** session; do not trust a `0` return.

### H2 — OTP programmed a key different from the one used to sign (H2a: cache, H2b: representation)

The payload never performs cache maintenance over `otp_data` before the SMC,
while the reference recipe explicitly does `dc civac; dsb; isb`. It also never
confirms the write with a post-fuse read (`0x101` is diagnostic only, and
`0x112`/`0x113` were not called after the fuse). If EL3 read stale or partially
visible memory, it could have programmed a different key — or rejected the
struct (which should have halted, see §1).

- Test: an ISP/EUB read of OTP is not generally possible; the practical test is
  whether a chain HMAC'd with a *different* key interpretation boots.
- Next-device fix: clean+invalidate `otp_data`, and read back the fused key
  state in-session before flashing anything.

### H3 — `fld.bin` ST1 layout assumption is self-consistently wrong

Our verifier and our signer share the same model of the ST1 footer (bl1 length
from `u32[0]×512`, footer at `bl1_len−2360`, pub blob at `+1288..+1812`, HMAC at
`+1812..+1844`, HMAC over `st1_pub[:136]`). The offline audit passes 69/69, but
it can only prove internal consistency. The M35 ST1 layout was described as a
"remaining unknown" early on and then *measured* — if the measurement is right
this is unlikely, but it is the classic self-referential failure.

- Falsified only by a boot or by ROM/BL0 disassembly showing different offsets.

### H4 — `BL0` verifies more than the ST1 HMAC + BL1 signature

We replaced ST1/ST2 keys. If `BL0` also requires, e.g., a Samsung-root signature
on a component we treated as replaceable, or a matching anti-rollback/secure-boot
version in OTP, the chain is rejected regardless of KEY2.

- The `0x112` (anti-rollback) and `0x113` selectors exist and were never read
  post-fuse. An anti-rollback mismatch is a real candidate.

### H5 — the fuse also enables protection that blocks later writes (order bug)

Our payload fuses **first**, then flashes. The analysis document contains both
orderings: §1 says "flash first, then fuse", §19.4 says "the reference fuses
FIRST". If `0x17` finalizes the key and enables write protection on the boot
LUNs (or changes RPMB state), the first `blk_bwrite` could fail → `halt_flash`
after the fuse → state C. This is a concrete, testable divergence.

- Next-device fix: resolve the contradiction; prefer flash-first so every write
  can be read back before the fuse is spent, and verify at least one boot
  partition write *after* the fuse before resetting.

### H6 — post-fuse writes lost because nothing was flushed/synced

The payload issues `blk_bwrite` in a loop and immediately resets. There is no
UFS cache flush and no barrier. The stock-flash path survived the same reset, so
this is a lower-probability variant of C, but it is unverified for the
post-fuse case.

### H7 — `KEY2` here is not the ST1 HMAC key

`0x101` is documented as "USE_ROM_SEC_BOOT_KEY read". If `0x16` writes a
different slot than the one `BL0` uses for the ST1 HMAC, the fuse is
irrelevant and the result is D.

---

## 4. What the symptoms rule out

- **Pre-flight abort**: no. A pre-flight failure resets; the device would have
  re-enumerated (proven repeatedly with `--selftest`).
- **Payload never ran**: no. It left the LOKE session the same way the
  validated payloads did.
- **SMC `0x16`/`0x17` returned non-zero**: no. That halts before any flash, and
  a power cycle would have booted the stock phone.
- **A single wrong binary byte caught by pre-flight**: no. Pre-flight only
  checks the staged bundle's hash against the table; it cannot see whether
  `BL0` will accept the chain.

---

## 5. Recovery plan

### Tier 0 — non-invasive (already tried)

Wall-charge 30+ min, force-off, Power / Power+VolDown / Power+VolUp+VolDown,
different cable/port, watch `dmesg -w` for anything (`04e8:*`, `1234:*`).
If anything enumerates, stop here and read the OTP selectors and partition
hashes before doing anything else.

### Tier 1 — UART (highest information per dollar)

Exynos boards usually expose a debug UART (TX/RX/GND pads) and `BL0` prints
verification failures. If the pads can be found (service manual, board photos,
test points under the shield), a 1.8 V USB-UART adapter gives the exact reason:
HMAC mismatch, signature failure, anti-rollback, or "no bootable image".
This is the only cheap way to distinguish H3/H4/H7 from H1/H2/H5.

### Tier 2 — EUB (Exynos USB Booting)

Short the EUB test points and look for a `1234:*` device. Two questions, both
unknown for this unit:

- does the ROM expose USB at all with KEY2 fused? and
- does EUB accept a payload signed with the **fused** key?

If EUB accepts a correctly-signed payload, it can be used to inspect/dump the
UFS and to retry a chain. If it enforces Samsung's key, it is closed.

### Tier 3 — ISP / raw UFS programming (the decisive experiment)

A UFS programmer (EasyJTAG, Medusa, UFI, or a repair shop with one) can read and
write the boot LUNs directly, bypassing `BL0`. Two uses:

1. **Diagnose**: dump `fld.bin` (LUN 1) and `sboot.bin` (LUN 0) and compare to
   the stock and candidate hashes. This tells us how far the flash got:
   - all stock → the flash loop never ran (contradicts §1, so unlikely);
   - `fld.bin` re-signed, `sboot.bin` stock → halted mid-flash (H5/H6);
   - all re-signed → the chain was written and `BL0` rejected it (H1–H4/H7).
2. **Experiment**: write the **stock** chain back and power on.
   - boots → the fuse never took (H1 or H2-noop). The phone is recovered, and
     we have proof the selectors did nothing on this SoC.
   - does not boot → the fuse took. Stock can never boot again; only a correct
     re-signed chain can, and we must iterate on W/K.

This stock-rewrite test is safe (the device is already dead) and is the single
most informative action available. It also *is* the recovery path in the H1
case.

### Tier 4 — mainboard replacement

KEY2 lives in SoC OTP. A new mainboard/SoC is the only guaranteed restoration
of a stock-bootable device. Everything above is diagnostic or a long shot.

**Keep the dead board.** It is the only physical record of what the run did,
and it is the only object on which the decisive stock-rewrite test (Tier 3) can
ever be performed. A board swap restores the phone; the old board stays as the
research artifact.

---

## 6. Recovery decision tree

```
any USB enumeration?
├─ yes (Download Mode)  -> read 0x101/0x112/0x113, hash fld/sboot
│                          stock  -> nothing fused; re-run pipeline (fixed)
│                          resigned -> fix chain before any reboot
├─ yes (MTP/Android)    -> success
└─ no
   ├─ UART available?   -> read BL0 failure reason; goto the matching hypothesis
   ├─ EUB works?        -> dump/repair via EUB, or confirm it is key-locked
   ├─ ISP available?    -> dump chain (diagnose) + write stock (decisive test)
   └─ none              -> mainboard replacement, or keep as a paperweight
```

---

## 7. If the phone is recovered (or on the next device)

Whatever the ISP/stock test shows, it changes the next attempt:

- **stock rewrite boots** → `0x16`/`0x17` are wrong/no-op on `s5e8835`. Do not
  fuse again until the real selector and its post-write read are proven on a
  sacrificial unit. Treat "SMC returned 0" as meaningless.
- **stock rewrite does not boot** → the fuse took and the chain was rejected.
  Then the priority is: (a) read `0x112`/`0x113` post-fuse in-session, (b)
  clean+invalidate `otp_data` before the SMC, (c) prefer flash-first + readback,
  (d) disassemble `BL0`/`BL1` to confirm the exact HMAC input and any extra
  checks, (e) only then iterate on the chain.

Both paths are already folded into `docs/KEY2_FUSE_STEP_BY_STEP.md` §12.

---

## 8. Honest assessment

- The phone is not recoverable by software. Tier 1–3 need physical access;
  Tier 4 needs money.
- The most likely explanations are H1 (selectors were a no-op) and H2 (the
  programmed key does not match the signing key), with H5/H6 (order/flush) close
  behind. H3/H4/H7 are possible but less likely given the measured layout and
  the 69/69 self-consistency check.
- A stock rewrite over ISP is the only test that cleanly separates "fuse was a
  no-op" from "fuse took and the chain was rejected", and it doubles as a full
  recovery in the no-op case.
- If no ISP/UART access is practical, the rational move is to keep the device as
  the record of the experiment and apply the P0 changes in the step-by-step
  guide to the next unit.
