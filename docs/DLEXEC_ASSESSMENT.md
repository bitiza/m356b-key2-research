# dlexec (s5e99x5) — assessment for the M35 KEY2 port

Source: `ivoszbg/s5e99x5-dlexec` (targets s5e9945 / S25 FE, bit-4 INS firmware).
Read-only analysis; the repo's `AGENTS.md` asks LLM agents not to contribute
code there, so nothing in this note is a patch for that project.

---

## 1. What dlexec actually does

It runs an EL1 payload from download mode with the MMU off, using three
primitives that are independent of Gabriel's reply-callback trick:

### 1.1 Arbitrary write — decompressor cursor walk

```
outBase = 0xc8000000                     // fixed, below LK (0xf4800000)
walk(span)  -> putBlock(0x100000, ...)   // each stored block advances the cursor
writeMem(addr, data):
    walk(addr - outBase)
    bigTransfer(0x2100000, invoke, {0: blockHeader(len(data)) + data})
```

* `putBlock` = op 102 sub 6 (8-byte stored block: `len|0x80000000` + 4 zero
  bytes) then op 102 sub 7 with the scratch partition.
* The walk moves the worker's output cursor by `0x100000` per call, so reaching
  LK costs `0x2c800000 / 0x100000 ≈ 712` calls.
* `bigTransfer` sends a >32 MB transfer, which routes the USB data into the
  output buffer, and commits only the first block — so `data` lands at
  `outBase + span = addr`.

This is the same `0x80000000` stored-block construct we found on M35, but used
with a **low** output base and a **persistent** cursor.

### 1.2 Arbitrary read — repointed PIT pointer

```
writeMem(pitPtr, u48(addr))    // v3_priv.pit, 6-byte packed pointer
writeMem(commandMode, 1)       // 1 == GET/upload
op 101 sub 2, chunks of 500    // streams from *(pitPtr)
```

So op 101 is not tied to the real PIT partition: it streams from a global
pointer the host can rewrite.

### 1.3 Control flow — error-reply dispatch function pointer

```
regions = {
  payloadBase (0xc8000000): payload,
  ctxAddr     (0xe0000000): forged CONTEXT_RESTORE frame,
  mmuoffStack (0xe0010000): [0]=0, [8]=payloadBase,
  replyDispat (0xf4c738a0): ctxRestore,   // v3_priv + 0x8a0
  replyErrPtr (0xf4f2676e): ctxAddr,      // becomes x0 at the hijack
}
cmd(101, 9)                                // deliberate error reply
```

The error-reply path does `(*replyDispat)(replyErrPtr)`. `ctxRestore`
(`0xf49448e0`, "mov sp,x0; load ELR/SPSR from [x0+0x100]; restore x0..x30;
eret") pivots to the forged frame, `eret`s to `clean_dcache_all`, which returns
into an `ldp/br` gadget that reloads x30 = payload and jumps to `mmu_disable`,
which clears SCTLR_EL1.M|C and returns into the payload.

Result: arbitrary code at EL1, MMU off, before the kernel. The README notes this
can be extended to fusing KEY2, because the payload runs with
`CM_OTP_SW_BLOCK` out of the way.

---

## 2. Why this matters for M35

It removes two of the blockers we recorded:

| Blocker (our notes) | dlexec's answer |
|---|---|
| "No host-controlled destination in the download path" | The destination is the decompressor's *cursor*, which the host advances with stored blocks. No pointer field needed. |
| "The reply object has no callback" | The hijack target is a **different** function pointer: the error-reply dispatcher in `v3_priv`, which exists even though the reply object is a plain buffer. |

It also confirms that the family keeps writable indirect-call pointers in BSS
and that a download-mode-only EL1 payload is a solved problem on this LK
generation.

---

## 3. What already maps on M356B

### 3.1 The send trampoline is a hijack target (new finding)

`FUN_001008bc`, the send primitive used by the reply path and PIT chunks, is a
trampoline:

```
1008bc  adrp x8, 0xf4ca5000
1008c4  ldr  x2, [x8, #0xfa0]     ; *(0xf4c40fa0)
1008c8  br   x2
```

and `FUN_001008d0` does the same through `*(0xf4c40fa8)`. Both globals are in
LK BSS and are initialised at boot by `FUN_001008e4` to the two USB TX
functions (`0xf4874910`, `0xf4874930`).

| Global | Runtime | Use |
|---|---|---|
| TX slot A | `0xf4c40fa0` | every `FUN_001008bc(buf,len)` send |
| TX slot B | `0xf4c40fa8` | every `FUN_001008d0(buf,len)` send |

Overwriting slot A with a `CONTEXT_RESTORE`-style gadget gives the same hijack
as dlexec's `replyDispat`, triggered by any reply — including the deliberate
op 101 sub 9 error. This is a better target than the display hooks
(`0xf4c9bab8/…`) because it is on the reply path itself.

### 3.2 The stored-block construct is present

`0x80000000` stored blocks, `0x100000` block size, 4-byte dummy body — all
present (see `PORT_NOTES_s5e8835.md` §4.1), and the download buffers match the
family constants.

---

## 4. The one open question: the cursor base and persistence

dlexec needs `outBase < target` and a cursor that survives across `putBlock`
calls. On M356B we measured:

* the v3 SMP worker applies stored blocks at **`0x89a010000 + x22`**, and
  `x22` is reset per job (`0x1aef78`);
* the job's carried size `[ctx+0x3c]` is **read-only** in the worker and capped
  at `0x1e00000` (30 MB).

`0x89a010000` is above LK (`0xf4800000`), so a forward walk from there can never
reach LK — the opposite of the s5e9945 situation (`0xc8000000`).

But there are three indications the M35 picture is not complete:

1. The s5e8825 ground truth in `resolve.py` uses **`out = 0xc5000000`**, and M35
   has a `0xc5000000` staging copy in the commit path (`0x1adea0`,
   `0x7000000` cap). A low base exists in the family.
2. M35's small-transfer destination resolves to **`0xce800000`** (`FUN_001555e0`
   → `mov w0,#-0x31800000`) when the SMP flag is set — also below LK.
3. The A53/A55/9945 `outBase` values are all low (`0xc5000000`, `0xc8000000`),
   so a high `0x89a010000` would be an outlier worth re-checking.

So the question is which buffer the *Odin compressed path* (the one `putBlock`
and `bigTransfer` drive) actually applies blocks to on M35, and whether the
cursor is the per-job `x22` or a separate v3 global written by the submitter.

### 4.1 Measured: no host-influenced base reaches LK on M356B

Every candidate destination the host can influence, with the cap the code
enforces, versus LK at `0xf4800000`:

| Buffer | Base | Cap | Top | Reaches LK? |
|---|---|---|---|---|
| v3 worker output | `0x89a010000` | 30 MB | `0x89be10000` | above (wrong direction) |
| small RX (`FUN_001555e0`) | `0xce800000` | `0x7000000` | `0xd5800000` | no, 0x1f000000 short |
| big RX | `0x880010000` | `0x9800000` | `0x889810000` | above |
| staging (`0xc5000000`) | `0xc5000000` | `0x7000000` | `0xcc000000` | no, 0x28800000 short |
| parallel base | `0xce800000` | `0x7e00000` | `0xd6600000` | no, 0x1e200000 short |

So the cursor walk, as measured here, cannot be aimed at LK from any of the
five bases. On s5e9945 the walk distance is `0x2c800000` (712 MB), i.e. far
beyond M35's `0x7000000` cap, which confirms dlexec's cursor is the
decompressor's own state and not this counter.

### 4.2 How to settle it

Static:

* decompile `FUN_001aec68` / `FUN_001aed30` (the SMP submit/consume pair) and
  the job struct built by `FUN_00155610`, and find where `[ctx+0x20]` and
  `[ctx+0x3c]` come from;
* look for a v3 "output cursor" global written by the op-100/op-102 handlers,
  i.e. the M35 analogue of `outBase`/cursor in dlexec's `session`.

Dynamic (recommended):

* we already have a Unicorn harness for the decoder; the same technique can
  emulate `FUN_001ac0e2`+worker with a recorded `putBlock`/`bigTransfer` packet
  sequence and watch where the second block lands. No device needed.

---

## 5. Bottom line

`dlexec` is meaningful: it is a complete, tested demonstration that this LK
generation can be taken from download mode to EL1 with no reply callback, using
a cursor-walk write and an error-reply dispatch pointer. On M356B we have
already located the analogous dispatch target (`0xf4c40fa0`).

Measured on M356B, the geometry blocks the adaptation: the decompressor output
is above LK and resets per job, and every low buffer is capped well below LK.
The dlexec template would apply to this LK generation if a build put the
compressed output at a low address (as s5e8825 and s5e9945 do) or if a second
decompressor path with a persistent cursor exists. Neither is present in the
M356B image as read here.

This is a difference in the SoC's memory map, not in the code family: the v3
buffers on s5e8835 live at 36-bit addresses (`0x890010000`), while on s5e9945
the same protocol uses `0xc8000000`. The exploit chain follows the map.
