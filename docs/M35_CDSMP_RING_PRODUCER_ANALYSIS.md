# M35 (s5e8835) — CD-SMP ring-A entry producer analysis

Firmware `M356BXXU8DZE3`, LK image. `runtime = 0xf470f000 + file_offset`.
All addresses are runtime (virtual) addresses.

This document supersedes the address set in `KEY2_FUSE_ANALYSIS.md` §36/§37.
The earlier sections contained a systematic off-by-`0x1000` typo in the worker
addresses (`0xf48bef18/1c/24/50` for `0xf48bdf18/1c/24/50`); the correct
addresses and the full producer data-flow are here.

## 1. Scope

The CD-SMP ("compressed download, single/multi-partition") worker consumes
**ring A** — a 0x40-byte request entry — decodes its payload, and produces
decoded output into **ring B** (drained by the flash loop `0xf48629d8`). This
document answers the *producer* half of ring A:

* which functions allocate/obtain the ring-A entry,
* which functions populate its fields,
* the origin of each field (`+0x20` source pointer, `+0x28` copy length,
  `+0x38` valid flag, `+0x3c` budget),
* whether the budget is calculated, copied, inherited, or constant,
* whether there are multiple producer paths,
* how the queue relates to commands 102/6 and 102/7,
* which fields survive context re-initialisation.

## 2. Ring-A entry layout (consumer view, `0xf48bde48`)

The worker `0xf48bde48` (no direct `bl` caller — started via a function
pointer) reads the current entry through the pointer stored at `0xf4ef2e98`:

| offset | width | consumer read | role |
|---|---|---|---|
| `+0x00..+0x1f` | 0x20 B | — | name / declaration string (≤ 0x1f bytes, NUL-terminated) |
| `+0x20` | 8 B | `0xf48bdf50` (`ldp x1,x2,[x26,#0x20]`), `0xf48be090` | source pointer |
| `+0x28` | 8 B | `0xf48bdf50` | copy length (bytes copied into decode buffer) |
| `+0x30` | 4 B | `0xf48bdff0`, `0xf48be27c` | secondary selector field |
| `+0x38` | 4 B | `0xf48bdf1c` (`ldr w8,[x26,#0x38]`) | decode-enable (skip selector) |
| `+0x3c` | 4 B | `0xf48bdf24` (`ldr w20,[x26,#0x3c]`) | block-budget source |

The consumer sequence (addresses corrected):

```
0xf48bdefc  ldr  x22,[x20,#0xe98]   ; entry pointer  (x20 = 0xf4ef2000)
0xf48bdf18  ldr  x26,[x20,#0xe98]   ; entry pointer (re-read after dequeue)
0xf48bdf1c  ldr  w8, [x26,#0x38]    ; decode-enable (skip selector)
0xf48bdf20  cbz  w8, #0xf48be060    ; == 0 -> drain/free (no decode); != 0 -> decode
0xf48bdf24  ldr  w20,[x26,#0x3c]    ; budget source (request length, bytes)
0xf48bdf28..0xf48bdf3c             ; round up to 1 MiB (see §5)
0xf48bdf48  cmp  w20,#0x1e00001    ; reject budget source >= 30 MiB
0xf48bdf50  ldp  x1,x2,[x26,#0x20] ; x1 = source ptr, x2 = copy length
0xf48bdf54..0xf48bdf5c             ; memcpy(0x898010000, x1, x2)
0xf48bdf68  asr  w8,w21,#0x14      ; blocks = budget >> 20
0xf48bdf80  csinc w24,w8,wzr,gt    ; blocks = max(1, blocks)
0xf48bdff0  ldr  w8,[x26,#0x30]    ; secondary selector
0xf48be090  ldr  x8,[x26,#0x20]    ; source ptr (free decision; 0x880010000 = inline)
```

## 3. Producer chain

```
command router 0xf48bb684
        |
        v
op-102 sub-dispatch 0xf48bc898            (bitmask on sub byte)
        |  sub 3,7 (mask 0x88) -> 0xf48bc91c -> 0xf48bc950
        |
        +-- sub == 0 : 0xf48bca14 -> submit_A (0xf48bb310)
        |   (second path) 0xf48bd060 -> submit_A
        +-- sub == 1 : 0xf48bcbd4 -> submit_B (0xf48bb3cc)
        |
        v
submit_entry 0xf4864610                    (builds the 0x40-byte entry)
        |
        v
enqueue 0xf48bdd30                         (lock 0xf4ef2d88, signal 0xf4ef2dd0)
        |
        v
ring_write 0xf49364f0                      (copies the entry into ring A)
        |
        v
consumer 0xf48bde48 (worker)
```

## 4. Instruction-level data-flow table

Entry fields are written by `submit_entry` (`0xf4864610`) into a stack struct
at `sp+0x10`, which becomes the entry. Argument registers are mapped at the
function head:

```
0xf4864630  mov x21, x5      ; arg5
0xf4864634  mov w23, w4      ; arg4
0xf4864638  mov w20, w3      ; arg3
0xf486463c  mov x19, x2      ; arg2
0xf4864640  mov x22, x1      ; arg1
0xf4864644  mov x24, x0      ; arg0
```

| field | producer fn | instr addr | source | transformation | dest | evidence |
|---|---|---|---|---|---|---|
| name `+0x00` | `0xf4864610` | `0xf4864684` (`bl 0xf485bd88`) | `arg0` (x24) | memcpy ≤ 0x1f + NUL | `sp+0x10` | D |
| source ptr `+0x20` | `0xf4864610` | `0xf48646a4` (`stp x22,x8,[sp,#0x30]`) | `arg1` (x22) | none | `entry+0x20` | D (origin T) |
| copy len `+0x28` | `0xf4864610` | `0xf486468c` (`csel x8,x19,x21,eq`) + `0xf48646a4` | `arg2` or `arg5` | `(arg4==0) ? arg2 : arg5` | `entry+0x28` | D |
| secondary `+0x30` | `0xf4864610` | `0xf486469c` (`str w20,[sp,#0x40]`) | `arg3` (w20) | none | `entry+0x30` | D (role P) |
| valid `+0x38` | `0xf4864610` | `0xf48646a0` (`stp w23,w19,[sp,#0x48]`) | `arg4` (w23) | none | `entry+0x38` | D |
| budget `+0x3c` | `0xf4864610` | `0xf48646a0` (`stp w23,w19,[sp,#0x48]`) | `arg2` (w19) | none | `entry+0x3c` | D |

Evidence key: **D** = the exact store instruction is identified and its source
register value is traced; **T** = the value's ultimate origin is traced through
calls, but its final assignment (e.g. a DMA buffer) is medium confidence; **P**
= the field's role is identified by the consumer but its precise semantic is
not fully decoded.

### 4.1 Field origins (arg1..arg5)

Both submit handlers pass the same shape; `arg2` is always
`ldrsw [request+0x00]` — the request's 32-bit length field.

`submit_A` `0xf48bb310`:

```
0xf48bb34c  mov  x19, x0          ; arg1 (source) = function arg0
0xf48bb350  ldp  w0,w21,[x1,#0xc] ; arg3 (secondary) = [request+0x10]
0xf48bb354  ldrsw x20,[x1]        ; arg2 (budget)   = *(int32*)request
0xf48bb398  bl   0xf48bc884       ; arg4 (valid)    = [0xf4ef2c58]
0xf48bb3a0  bl   0xf48bc870       ; arg5 (override) = [0xf4ef2c54]
```

`submit_B` `0xf48bb3cc`:

```
0xf48bb3e8  ldrsw x19,[x1]        ; arg2 (budget)   = *(int32*)request
0xf48bb3ec  ldr  w20,[x1,#0xc]    ; arg3 (secondary) = [request+0xc]
0xf48bb3f0  mov  x21, x0          ; arg1 (source) = function arg0
0xf48bb434  bl   0xf48bc884       ; arg4 (valid)    = [0xf4ef2c58]
0xf48bb43c  bl   0xf48bc870       ; arg5 (override) = [0xf4ef2c54]
```

The getters:

```
0xf48bc870  -> w0 = [0xf4ef2c54]   ; copy-length override source
0xf48bc884  -> w0 = [0xf4ef2c58]   ; valid-flag source
```

### 4.2 Budget: copied, not calculated at submit time

`entry+0x3c` receives `arg2` unchanged — the budget is **copied** verbatim from
the request length into the entry. The *calculation* (rounding up to blocks)
happens only in the consumer (`0xf48bdf28..0xf48bdf68`, §5). So:

* the budget is **inherited** from the request length (arg2), which in turn is
  **read** from `[request+0x00]` — not a constant, not a session global;
* it is **not** derived from the 102/6 declared size, and **not** computed at
  the producer.

## 5. Budget arithmetic (consumer, `0xf48bde48`)

```
0xf48bdf24  ldr  w20,[x26,#0x3c]    ; budget source b (request length)
0xf48bdf28  mov  w8,#0xfffff
0xf48bdf2c  mov  w9,#0x1ffffe
0xf48bdf30  add  w8,w20,w8         ; b + 0xFFFFF
0xf48bdf34  add  w9,w20,w9         ; b + 0x1FFFFE
0xf48bdf38  cmp  w8,#0
0xf48bdf3c  csel w21,w9,w8,lt      ; signed-overflow guard
0xf48bdf48  cmp  w20,#0x1e00001   ; reject b >= 30 MiB + 1
0xf48bdf68  asr  w8,w21,#0x14      ; blocks = round_up(b) >> 20
0xf48bdf80  csinc w24,w8,wzr,gt    ; blocks = max(1, blocks)
```

For the valid range `1 <= b <= 0x1e00000` the guard never fires and:

```
blocks = max(1, (b + 0xFFFFF) >> 20)   ==   max(1, ceil(b / 1 MiB))
```

This is a **round-up**, not the floor `b >> 20` that the earlier model and
`model_odin_state.py` (pre-correction) used. `model_odin_state.parse_frame`
now implements `budget_bytes` with the round-up and the `0x1e00001` guard.

## 6. Copy length vs budget

The two fields are selected by `arg4` (= `entry+0x38` = `[0xf4ef2c58]` =
`(mode == 5) ? 1 : 0`):

* **Decode path (`arg4 != 0`, mode 5):** `entry+0x28 = arg5 = [0xf4ef2c54]` =
  the 102/6 declared size. This is the normal path (102/5 sets mode 5).
* **Drain path (`arg4 == 0`, mode 0):** `entry+0x28 = arg2` = the request
  length, but the entry is drained (no decode).

So in the normal path the copy length equals the declared size, while the budget
(`entry+0x3c`) equals the request length (`args[1]`). The two fields are stored
at different offsets (`+0x28` vs `+0x3c`) and read by different consumer
instructions (`0xf48bdf50` vs `0xf48bdf24`); they are **independent**.

## 7. Relationship to commands 102/6 and 102/7

The op-102 sub-dispatch `0xf48bc898` bitmask-routes on the sub byte
(`cmp w8,#7` at `0xf48bc8dc`, masks `0x23`/`0x44`/`0x88` at
`0xf48bc8f4`/`0xf48bc900`/`0xf48bc914`):

| mask | subs | handler | role |
|---|---|---|---|
| `0x23` | 0, 1, 5 | `0xf48bca1c` | copy/echo |
| `0x44` | 2, 6 | `0xf48bca94` -> `0xf48bcb20` | **102/6 init**: sets session globals |
| `0x88` | 3, 7 | `0xf48bc91c` -> `0xf48bc950` | **102/7 chunk**: submits to ring A |

* **102/6 (sub 6)** does **not** submit a ring-A entry. It stores two session
  globals that later requests inherit, then calls context init `0xf48be3dc`:
  ```
  0xf48bcb68  str w11,[x8,#0xc58]   ; [0xf4ef2c58] = (w22 == 5) ? 1 : 0  (valid flag source)
  0xf48bcb6c  str w20,[x9,#0xc54]   ; [0xf4ef2c54] = w20                 (copy-length override source)
  ```
  (`0xf4864734` is the 102/6 handler; it calls `0xf48be3dc` from `0xf48647e4`.)

* **102/7 (sub 7)** is the path that reaches `submit_A`/`submit_B` and thus
  produces ring-A entries. The budget source is read from the **request
  struct's first field** (`ldrsw [request+0x00]`), which is the request's own
  length — not the 102/6 declared size.

This is the direct static explanation of the hardware result: declaring N MB in
102/6 only changes the session arithmetic and the context init; it never
changes the per-request budget, which is fixed by the 102/7 request length.

## 8. Allocation and context re-initialisation

* **Allocation**: `0xf48be3dc` (context init, called from the 102/6 handler)
  copies a 0x50-byte descriptor into `0xf4ef2e40`, then
  `malloc`s the ring-A entry buffer (`0xf48be448` -> `0xf4ef2e98`) and the
  ring-B output buffer (`0xf48be458` -> `0xf4ef2ea8`), and initialises ring A
  (`0xf48be4f4` -> `0xf4936470`).

* **Field population**: `submit_entry` builds the entry on its stack and
  `enqueue` (`0xf48bdd30`) writes it into ring A via `ring_write`
  (`0xf49364f0`), which copies `size` bytes from the stack entry into the ring
  buffer and advances the write cursor.

* **Which fields survive re-init**: none of the *per-request* fields
  (`+0x20/+0x28/+0x30/+0x38/+0x3c`) survive a 102/6 context re-initialisation —
  the entry buffer is freshly `malloc`'d and the ring is re-`ring_init`'d. The
  only values that persist across re-init are the session globals `0xf4ef2c54`
  and `0xf4ef2c58` (set by 102/6) and the descriptor at `0xf4ef2e40` (which is
  overwritten by the new descriptor on each init).

## 9. Multiple producer paths

There are **three** submit call sites feeding one entry builder:

| call site | function | path |
|---|---|---|
| `0xf48bca14` | `0xf48bc898` (dispatch) | sub 0 -> `submit_A` |
| `0xf48bd060` | `0xf48bc898` (dispatch) | second `submit_A` path |
| `0xf48bcbd4` | `0xf48bc898` (dispatch) | sub 1 -> `submit_B` |

All three converge on `submit_entry` `0xf4864610`, so the entry layout is
uniform; the only difference is which submit handler (and therefore which
request-struct offsets feed `arg3`) is used.

## 10. Confidence classification

* Entry layout and field offsets: **high** (consumer reads at `0xf48bdf18..50`
  match the submitter stores at `0xf486469c/a0/a4` byte-for-byte).
* Budget source = `[request+0x00]`: **high** (`ldrsw [x1]` in both submit
  handlers; copy length == budget in the normal path is self-consistent).
* Budget arithmetic (round-up, min 1, 30 MiB guard): **high** (exact
  instruction sequence decoded).
* 102/6 vs 102/7 split: **high** (bitmask sub-dispatch decoded; 102/6 handler
  `0xf4864734` calls `0xf48be3dc`; 102/7 handler reaches the submit path).
* `+0x30` (secondary) field's semantic: **medium** (produced from `arg3`, read
  by the consumer at `0xf48bdff0`/`0xf48be27c`, but its exact meaning is not
  fully decoded).
* `+0x20` source pointer's ultimate DMA allocation: **medium** (traced to the
  request buffer pointer passed through the dispatch; the consumer's comparison
  against `0x880010000` at `0xf48be09c` identifies the inline-buffer marker).

## 11. Established vs unknown

**Established (static):**

* the ring-A entry is 0x40 bytes; fields `+0x20/+0x28/+0x30/+0x38/+0x3c` are
  produced by `submit_entry` `0xf4864610` from args `x1..x4` (and `x5` for the
  copy-length override);
* the budget source is `[request+0x00]` (request length), copied unchanged, and
  rounded UP to 1 MiB blocks in the consumer (min 1, 30 MiB guard);
* the copy length is a separate field that equals the budget only in the normal
  path;
* 102/6 sets session globals `0xf4ef2c54`/`0xf4ef2c58` and initialises the
  context; 102/7 submits the ring-A entries;
* per-request fields do not survive context re-initialisation.

**Unknown (not resolved here):**

* the exact semantic of `entry+0x30` (the `arg3` field);
* the ultimate DMA buffer the `+0x20` source pointer references in the
  non-inline path, and its allocator;
* the ring-B consumer contract (drain -> `blk_bwrite`) is only medium
  confidence, per `M35_V3_DECOMPRESSION_CALLGRAPH.md` §6.
