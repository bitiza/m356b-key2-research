# M35 × dlexec — port scaffold

Status: **all control-flow pieces exist on M356B**. The open item is the write
primitive (cursor walk). This note records the exact addresses so the port can
be built the moment that is confirmed.

Reference: `ivoszbg/s5e99x5-dlexec` (S25 FE / s5e9945, bit-4 INS).
Our S25 FE image (`S731BXXS4AZA2`) reproduces dlexec's gadget addresses exactly,
which validates the method of locating them in M356B.

Mapping for M356B: LK slice `0xf1000`, base `0xf4800000`, so
`file = 0xf1000 + (runtime - 0xf4800000)`.

---

## 1. The chain (same shape as dlexec)

```
trigger (op 101 sub 9 -> error reply)
  -> *(0xf4c40fa0)            ; TX trampoline, hijacked
  -> CONTEXT_RESTORE          ; mov sp,x0; ELR/SPSR from [x0+0x100]; restore; eret
  -> clean_dcache_all
  -> ldp x29,x30,[sp],#0x20 ; br x2
  -> mmu_disable              ; clear SCTLR_EL1/2/3 M|C, ret
  -> payload (EL1, MMU off)
```

For this to work the host needs two writes:

1. `0xf4c40fa0` ← `CONTEXT_RESTORE` address
2. `*(session+0x40)` (`0xf4ef2a4e`) ← the forged context address, because
   `FUN_001008bc` is called as `(buf = *(session+0x40), len = 8)` on the error
   reply, and `x0` becomes the context pointer for `mov sp,x0`.

## 2. M356B gadget table

| Role | Runtime | File | Evidence |
|---|---|---|---|
| CONTEXT_RESTORE | `0xf49370e0` | `0x2280e0` | `mov sp,x0; ldp x1,x2,[sp,#0x100]; eret` — also returned by `resolve.control_fns` |
| clean_dcache_all | `0xf481cfac` | `0x10dfac` | `mrs daif; msr daifset,#2; isb; dsb sy; mrs clidr_el1; …` |
| mmu_disable | `0xf481d484` | `0x10e484` | `mrs currentel; … and sctlr_elN,#~1; and #~4; msr; … ret` |
| mmu_enable | `0xf481d42c` | `0x10e42c` | sibling of the above |
| ldp/br x2 | `0xf4827120` | `0x118120` | `ldp x29,x30,[sp],#0x20; autibsp; br x2` |
| TX trampoline A | `0xf4c40fa0` | BSS | `ldr x2,[x8,#0xfa0]; br x2` in `FUN_001008bc` |
| TX trampoline B | `0xf4c40fa8` | BSS | same in `FUN_001008d0` |
| reply buffer pointer | `0xf4ef2a4e` | BSS | `session+0x40`, read by `FUN_001ac0f8` |

`resolve.control_fns` on M356B returns `(0xf49370e0, 0xf481d484, 0xf481d42c)`;
on the S25 FE image it returns `(0xf49448e0, 0xf4828eec, 0xf4828e94)`, which are
dlexec's own `ctxRestore` and `mmuDisable` values. That is the cross-check that
the M356B addresses are the right gadgets.

## 3. Staging area

dlexec stages the payload at `outBase` and the context at `0xe0000000`.
On M356B:

* the worker's low staging buffer is **`0xc5000000`** (`mov w8,#-0x3b000000`,
  file `0x1af1f0`), the exact analogue of the S25 FE's `0xc8000000`
  (`mov w8,#-0x38000000`, file `0xcca34`);
* `0xc5000000 + 0x7000000` staging cap, so a payload up to 112 MB fits the
  buffer region;
* both are below LK (`0xf4800000`), which is what a forward walk needs.

## 4. What is still missing

The arbitrary write. dlexec's `writeMem(addr, data)` walks a per-session byte
cursor to `addr - outBase` using 8-byte stored blocks, then sends the payload in
a big transfer.

### 4.1 Confirmed from the S25 FE decompile

`FUN_000cb0c4` (op 102) on the S25 FE is the same code as M35's `FUN_001ad898`.
In the SMP-off branch of sub 2/6 it selects:

```c
if (size < 0x1e00001) base = FUN_000707a0();   /* small */
else                  base = &DAT_c8000000;    /* big  */
...
session->dest = base;
dest = base + _DAT_0072a97c;                   /* + counter */
```

M35's `FUN_001ad898` is identical with `&DAT_c5000000` in the big branch. So
dlexec's `outBase = 0xc8000000` is the **big-transfer RX base**, and M35's
analogue is **`0xc5000000`** — 796 MB below LK, which is what a forward walk
needs.

The counter is capped at `0x7000000` and referenced only inside the op-102
handler (three sites on each build). It is incremented in the sub 3/7 path by
the command's size argument.

### 4.2 Resolution: which counter is the cursor

The decompiled handler (`FUN_000cb0c4` / M35 `FUN_001ad898`) advances
`_DAT_0072a97c` by `arg1` (the raw byte count, 8 per `putBlock`) and caps it at
`0x7000000`. That is the **upload/partition-write** counter, not the memory
cursor: the same value is what `FUN_000c9b40` uses to place the 8-byte commit
into the invoke partition.

The memory cursor lives in the **worker** (`FUN_000cc694` / M35
`FUN_001aee48`). The decompressed literal run is copied with

```c
dst = (w24 ? 0x89e010000 : 0xc8000000) + x21;   /* S25 FE */
dst = (w24 ? 0x89e010000 : 0xc5000000) + x20;   /* M35       */
memcpy(dst, src, len);
```

so the transfer output lands at `outBase + cursor`, where `cursor` is advanced
by the **declared stored-block length** in the 4-byte block header (that is what
`putBlock(step, ...)` declares). `walk()` sends one header-only block per
1 MiB and therefore advances the memory cursor by 1 MiB per block.

This is consistent with dlexec's own constants and comments
(`maxChunk = bigBlock - 4`, "the worker only honors the first bigBlock") and
with the fact that the same walk drives `writeMem` for LK BSS addresses such as
`pitPtr` on the S25 FE.

### 4.3 Decisive test: one session, three facts

`m35_exec.py selftest` performs, in a single LK session:

1. `writeMem(0xc5001000, "M35DLX1!")` and `writeMem(0xc5001800, "M35DLX2!")`
   — exercises the write primitive and the cursor arithmetic.
2. Repoints `pitPtr` at `0xc5000000`, sets `command_mode = 1`, and reads back
   0x2000 bytes — tells us whether the markers landed at `outBase+cursor`
   (`0xc5001000`), at `outBase` (`0xc5000000`), or nowhere.
3. Repoints `pitPtr` at `0xf4800000` and reads 0x80 bytes, comparing against
   `sboot.bin[0xf1000:]` — proves the read primitive returns real LK text.

A wrong cursor model only misfiles the writes inside the 0xc5000000 RX region
or LK BSS; nothing outside DRAM is touched.

### 4.4 Read window limit

`FUN_001ae070` case 2 rejects a chunk index `> 0x10` and caps each chunk at
500 bytes, so one `readMem` can fetch at most **0x2000 bytes**. dlexec's helper
implicitly honours this; the port enforces it.

### 4.5 Hijack path confirmed on M35

`FUN_001ac0f8` loads the reply-buffer pointer from `session+0x40`
(`0xf4ef2a4e`), writes `[op, ret]`, and calls `FUN_001008bc(buf, 8)`, which is
`(*DAT_00531fa0)()` — i.e. an indirect jump through **`0xf4c40fa0`** with
`x0 = *(session+0x40)`. On `param_1 == -1` (the error reply) it then also calls
`FUN_001008d0`, an indirect jump through **`0xf4c40fa8`** with
`x0 = *(session+0x48)` and `x1 = 0x400`.

So the M35 hijack is:

1. `0xf4c40fa0 <- CONTEXT_RESTORE (0xf49370e0)`
2. `session+0x40 (0xf4ef2a4e) <- ctxAddr`
3. send a request that produces an error reply (op 101 sub 9)

`CONTEXT_RESTORE` on M356B is instruction-identical to dlexec's
`0xf49448e0`, so `buildContext()` (elr/spsr at 0x100/0x108, x2 at 0x10,
x30 at 0xf0, sp at 0xf8) applies unchanged.

## 5. Test order

1. `selftest` (markers + LK read) — validates write, cursor unit, read.
2. `boot` a `reset` payload to validate the CONTEXT_RESTORE chain.
3. Only then consider anything touching OTP/fuses.
