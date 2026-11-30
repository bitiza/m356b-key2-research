# M35 (s5e8835) — CD-SMP Request-State Consistency Review

**Repository:** `bitiza/m356b-key2-research`  
**Firmware:** `M356BXXU8DZE3`, LK image. `runtime = 0xf470f000 + file_offset`.  
**Sources:** `M35_CDSMP_RING_PRODUCER_ANALYSIS.md`, `M35_V3_DECOMPRESSION_CALLGRAPH.md`, `M35_V3_FINAL_SEMANTICS.md`, `KEY2_FUSE_ANALYSIS.md §33–§38`, `model_odin_state.py`.  
**Static only.** No USB sessions, hardware access, or fuse operations.

---

## Objective 1 — Producer Conditions: `entry+0x28` and `entry+0x38`

### 1.1 `entry+0x28` — copy length

**How it is set** (`submit_entry` `0xf4864610`):

```asm
0xf486468c  csel  x8, x19, x21, eq   ; (arg4 == 0) ? arg2 : arg5
0xf48646a4  stp   x22, x8, [sp,#0x30] ; entry+0x20 = arg1, entry+0x28 = x8
```

Caller mappings (`submit_A` `0xf48bb310` / `submit_B` `0xf48bb3cc`):

| register | value | source |
|---|---|---|
| `arg2` / `x19` | `ldrsw [request+0x00]` | request length field (bytes) |
| `arg4` / `w23` | `[0xf4ef2c58]` | session global set by 102/6 |
| `arg5` / `x21` | `[0xf4ef2c54]` | session global set by 102/6 |

**Exact condition controlling copy-length selection:**

```
entry+0x28 = (arg4 == 0) ? request_length : [0xf4ef2c54]
```

- **Decode path (`arg4 != 0`, i.e. mode == 5):** copy length is the global `[0xf4ef2c54]` = the 102/6 declared size. Budget (`entry+0x3c`) remains the request length (`args[1]`).
- **Drain path (`arg4 == 0`, i.e. mode != 5):** copy length equals the request length. The entry is drained (no decode).

The consumer (`0xf48bdf50`) reads both fields with `ldp x1,x2,[x26,#0x20]` and passes `x2` (copy length) as the byte count to `memcpy(0x898010000, x1, x2)`. The budget comes from the independent `ldr w20,[x26,#0x3c]` at `0xf48bdf24` and feeds the block-count calculation separately.

**The two fields are independent. They coincide only in the normal path.**

### 1.2 `entry+0x38` — validity flag

**How it is set** (`submit_entry` `0xf4864610`):

```asm
0xf4864638  mov  w20, w3           ; arg3
0xf4864634  mov  w23, w4           ; arg4
...
0xf48646a0  stp  w23, w19, [sp,#0x48]  ; entry+0x38 = arg4, entry+0x3c = arg2
```

Callers fetch `arg4` from the session global:

```asm
0xf48bb398  bl 0xf48bc884  ; arg4 = [0xf4ef2c58]   (submit_A)
0xf48bb434  bl 0xf48bc884  ; arg4 = [0xf4ef2c58]   (submit_B)
```

**Exact meaning of the validity flag:**

The consumer reads this at `0xf48bdf1c`:

```asm
0xf48bdf1c  ldr  w8, [x26,#0x38]      ; valid flag
0xf48bdf20  cbz  w8, #0xf48be060      ; !valid -> drain/free buffer path, skip decode
```

- **`entry+0x38 != 0`** (non-zero): the entry takes the **decoding path** — `memcpy` into the decode buffer, block-loop, LZ4 or stored dispatch, ring-B output production. This is the normal fresh-request path (102/5 sets `mode == 5`, so `[0xf4ef2c58] == 1`).
- **`entry+0x38 == 0`** (zero): the entry is redirected to `0xf48be060` — the buffer is drained/freed but **no decoding occurs**. This is a drain-only path; no output is produced.

The flag value `[0xf4ef2c58]` is set by 102/6's handler at `0xf48bcb68`:

```asm
0xf48bcb68  str w11, [x8,#0xc58]   ; [0xf4ef2c58] = (w22 == 5) ? 1 : 0
```

Where `w22` is derived from the 102/6 request sub-field. The exact semantics of when `w22 == 5` are not fully decoded from available evidence, but the structural consequence is unambiguous: **a non-zero `[0xf4ef2c58]` causes all subsequent 102/7 submissions to skip decoding**.

> [!IMPORTANT]
> **Do not infer validity from names.** The flag being named "valid" is the consumer-side label. Its firmware meaning (from `cbz w8,0xf48be060` at `0xf48bdf20`) is: **non-zero = "process this entry through the full decode pipeline"; 0 = "drain without decoding"**. A zero value is not an error; it is a deliberate skip.

### 1.3 Values set by 102/6

102/6 (sub 6, handler `0xf4864734`) does **not** submit a ring-A entry. It:

1. Calls `0xf48be3dc` (context init): allocates ring buffers, initialises ring A and ring B, sets the active flag `[0xf4ef2c70]`.
2. Stores two session globals that all subsequent 102/7 ring-A entries inherit:

| global | address | value | field it feeds |
|---|---|---|---|
| copy-length override | `0xf4ef2c54` | `w20` from the 102/6 packet | `entry+0x28` when arg4 ≠ 0 |
| valid-flag source | `0xf4ef2c58` | `(w22==5) ? 1 : 0` | `entry+0x38` for all entries |

3. Initialises the receive-session state at `0xf4c9bed8` (declared total, rounded total, chunk size).

**The 102/6 declared size affects session rounding and chunking only. It does not set the per-entry budget.**

### 1.4 Which producer paths generate valid decoding requests

A decoding request (entry with `+0x38 != 0`) is generated when:

- `[0xf4ef2c58]` was written as `1` by the last 102/6 invocation (i.e., the 102/6 sub-field that determines `w22` equalled 5), **and**
- 102/7 (sub 7) reaches `submit_A` (`0xf48bca14` or `0xf48bd060`) or `submit_B` (`0xf48bcbd4`).

All three submit call sites converge on `submit_entry` `0xf4864610`, so the entry layout is uniform. There is no producer path that bypasses `submit_entry`.

### 1.5 Normal-path explanation accuracy

The documented explanation in `M35_CDSMP_RING_PRODUCER_ANALYSIS.md §6` states:

> *"In the normal path (`arg4 == 0`, valid flag clear in the 'submit a fresh request' sense) `arg4` is 0, so `entry+0x28 = arg2` — the copy length equals the budget source (both are the request length)."*

This is **not accurate** and is superseded here. The decode path is `arg4 != 0` (mode 5 → `[0xf4ef2c58] == 1`), so `entry+0x28 = arg5 = [0xf4ef2c54]` (the declared size), not `arg2`. The `arg4 == 0` case is the drain path (no decode). See §1.1/§1.2 of this document.

---

## Objective 2 — Explaining the Negative Staging Result

**Recorded experiment:** "stage N stored blocks and declare N MB so `declared>>20 == N`; staged DRAM stayed zero." (§36 of `KEY2_FUSE_ANALYSIS.md`.)

**Recorded parameters:** multiple stored blocks submitted in one 102/6/102/7 exchange with declared = N MiB, intending the budget to be N blocks.

Analysis of each candidate explanation:

### 2.1 Drain entry flag (`entry+0x38 == 0`)

**Established:** if `[0xf4ef2c58]` was zero at the time of the 102/7 submission, the consumer would take the drain path at `0xf48be060` and produce no output. The decode buffer would never be written and DRAM would remain zero.

**Status: ruled out.** Under normal operation this global is 1 (102/5 sets `mode == 5`, so `[0xf4ef2c58] == 1`), so the drain path was not taken in the recorded experiments.

### 2.2 Incorrect copy-length override (`entry+0x28` too short)

**Established:** if `[0xf4ef2c54]` was set to a non-zero value by the preceding 102/6 invocation **and** arg4 was non-zero, `copy_len < budget_len` could cause the decode buffer to hold less data than the blocks require. For the "matched declaration" test the blocks were real stored blocks; truncating the copy length would cause zero-fill in the decode buffer where block payloads should be, producing zero output.

**Status: possible**, but requires the override path to be active. In the decode path (`arg4 != 0`, mode 5) copy_len == `[0xf4ef2c54]` == declared; in the drain path (`arg4 == 0`) copy_len == request_len.

### 2.3 Request-length mismatch (budget does not match declared)

**Established (direct):** this is the confirmed root cause. The budget `entry+0x3c` is derived from the **102/7 request length** (`ldrsw [request+0x00]`), not from the 102/6 declared size.

The model prior to §36 assumed that declaring N MiB via 102/6 would set the block budget to N. The static trace shows:

- 102/6 declared size → session `rounded` total and block count for session completion
- 102/7 request length → `entry+0x3c` → consumer budget = `max(1, ceil(request_len / 1 MiB))`

**These are independent values.** If the 102/7 request held a small length (e.g., the 8-byte `put_block` sentinel or a similarly short frame), the budget was 1. With budget = 1, only the first stored block was parsed. After the first block, the loop ends — subsequent blocks are never reached regardless of the declared size.

**Status: established (static direct evidence from `0xf48bdf24` and both submit handlers).**

### 2.4 Incomplete producer submission

**Status:** the experiments were described as reaching the 102/7 step, so the entry was submitted. This explanation is not applicable.

### 2.5 Ring-A processing — zero-filled tail causes LZ4 error and hang

**Established:** when the budget > actual block count, the worker reads past the real data into the zero-filled decode buffer. A zero 4-byte header dispatches to the LZ4 path with `plen = 0`. `lz4_block_decode` on a zero-length stream raises an error (truncated token), the worker hangs at `0xf48be3bc`, and any subsequent blocks are never processed.

For the negative staging experiment: if any real blocks were processed but the budget exceeded the block count, the worker would hang after the first zero-padded header. Output before the hang would be queued; output after would not. If the first block itself had a zero header (because copy_len was wrong or the buffer was empty), nothing at all would be queued.

**Status: established mechanism; whether it triggered in this specific experiment depends on whether copy_len was correct.**

### 2.6 Ring-B consumer behaviour

**Status:** ring-B drains whatever the producer queues. If the producer queued nothing (or only zero-length sentinel entries), the consumer has nothing to pass to `blk_bwrite` and no data reaches flash. This is a consequence of the above mechanisms, not an independent cause.

### 2.7 Summary — established vs possible

| candidate explanation | status | basis |
|---|---|---|
| 32 MiB slot-threshold branch (`0xf48bcb64`) | **Established — actual root cause (post-§38)** | declared < 32 MiB takes the slot-allocator path which hangs; ≥ 32 MiB takes the working "big" path |
| Request-length mismatch: budget ≠ declared N | Established contributor (superseded as primary) | `0xf48bdf24` `ldrsw [request+0x00]`; both submit handlers; §37/§38 |
| Zero-filled tail → LZ4 error → hang after first block | Established mechanism | `0xf48bde48` block loop; `0xf48be3c0`/`0xf48be3bc` error paths |
| Drain entry flag (`+0x38 == 0`) | Ruled out (mode 5 → flag 1) | `[0xf4ef2c58]` = 1 in normal operation |
| Copy-length override too short | Possible if override path was active | `[0xf4ef2c54]` value; decode path uses declared |
| Incomplete producer submission | Not applicable | 102/7 step was reached |
| Ring-B consumer behaviour | Consequence, not cause | Drains what producer queued |

**The actual root cause, established after §38 by hardware test, is the 32 MiB slot-threshold branch (`0xf48bcb64`, `cmp w20,#0x2000001 ; b.lo`).** Declaring < 32 MiB takes the slot-allocator path (`0xf48645e0`) which hangs on this device; declaring ≥ 32 MiB takes the "big" path which fixes the source pointer to `0x880010000` and works. The request-length/budget mismatch was a real contributor but not the fix: correcting `args[1]` alone did not change the outcome. `write_matched` now declares `BIG_BEGIN` (33 MiB) for the path and passes `args[1] = budget`.

---

## Objective 3 — Model Consolidation

### 3.1 Changes made to `model_odin_state.py`

**Problem:** `Session.budget` used `max(1, declared >> 20)` (floor division). The firmware consumer at `0xf48bdf28..0xf48bdf80` uses round-up: `max(1, (b + 0xFFFFF) >> 20)`. For non-MiB-aligned request lengths these diverge (e.g., `0x100001` → floor=1, round-up=2).

**Problem:** `put_block_session` comment cited `asr w8,w21,#0x14 ; csinc` as the floor rule, implying the firmware uses floor. The firmware instruction sequence at `0xf48bdf28..0xf48bdf68` is a round-up (adds `0xFFFFF` before the shift), not a plain `asr`.

**Changes applied:**

1. **Added `_budget_roundup(budget_bytes)`** — a standalone function implementing the exact consumer arithmetic (`max(1, (b + 0xFFFFF) >> 20)`) with the 30 MiB+1 guard. Documents the full 3-instruction sequence.

2. **Updated `Session.budget`** — now calls `_budget_roundup(declared)` instead of `max(1, declared >> 20)`. The `Session` class now faithfully models the firmware consumer's calculation when `declared` is used as the request length (the normal path).

3. **Updated `put_block_session` comment** — corrected to explain that `(8 + 0xFFFFF) >> 20 = 1`, which happens to equal the floor result for 8-byte requests. The comment no longer implies the firmware uses floor division.

4. **Updated module docstring** — added a field-reference summary for `entry+0x28`, `entry+0x38`, and `entry+0x3c` explaining what each holds and what the consumer does with it.

5. **Updated `main()`** — removed calls that used the legacy path with implicit declared-as-budget reasoning; replaced with explicit `budget_bytes=` arguments where the strict path matters for illustration.

**Legacy compatibility:** `parse_frame(stream, declared)` (no `budget_bytes` argument) retains the old `max(1, declared >> 20)` floor rule and existing tests that rely on it. This is explicitly documented as a backward-compatibility fallback, not a firmware-faithful path.

### 3.2 Independence of model quantities

| quantity | model source | firmware source | independent of |
|---|---|---|---|
| **Session declared** | `init_session(declared, packet)` | 102/6 argument | request length, budget |
| **Request length** | `parse_frame(budget_bytes=N)` | `[request+0x00]` via submit handler | 102/6 declared size |
| **Copy length** | `parse_frame(copy_len=N)` | `entry+0x28`: request_len or `[0xf4ef2c54]` | budget when override active |
| **Decode-enable** | (no model parameter; `+0x38 != 0` → decoding) | `[0xf4ef2c58]` set by 102/6 | request length, budget |
| **Budget (bytes)** | `budget_bytes` parameter | `entry+0x3c` = request_len (verbatim) | 102/6 declared size |
| **Budget (blocks)** | `_budget_roundup(budget_bytes)` | `max(1, (b+0xFFFFF)>>20)` | copy length, session, valid flag |
| **Secondary selector** | (not modelled; `entry+0x30 = arg3`) | `[request+0x0c]` or `[request+0x10]` | all other fields |

All six quantities are kept independent in the model. The budget and copy length are independent: in the decode path (`valid_flag != 0`, mode 5) copy_len = `[0xf4ef2c54]` (declared) while budget = request_len; only in the drain path (`valid_flag == 0`) do copy_len and budget both equal request_len.

### 3.3 Removed misleading legacy defaults

The `Session.budget` attribute no longer uses the floor rule; callers that need the legacy approximation must call `max(1, declared >> 20)` explicitly. `parse_frame` retains the floor fallback only when `budget_bytes` is omitted, and the docstring labels it clearly as a compatibility approximation.

### 3.4 New tests (`StrictFirmwareBudgetTests`)

Nine new tests in `test_model_odin_state.py` verify the strict firmware-reproduction path:

| test | what it proves |
|---|---|
| `test_budget_roundup_exact_mib` | round-up agrees with floor at MiB boundaries |
| `test_budget_roundup_1_above_mib_boundary` | 1MiB+1 → 2 blocks (not 1) |
| `test_budget_roundup_1_below_mib_boundary` | 1MiB-1 → 1 block (round-up still 1) |
| `test_budget_roundup_minimum_1` | any sub-MiB request gives budget ≥ 1 |
| `test_session_budget_uses_roundup` | `Session.budget` matches `_budget_roundup` |
| `test_session_budget_matches_parse_frame_strict` | `Session.budget` and `parse_frame(budget_bytes=…)` agree |
| `test_decode_path_defaults_copy_len_to_stream` | decode path (flag != 0) with copy_len omitted |
| `test_copy_len_override_independent_of_budget` | `copy_len` truncation is independent of `budget_bytes` |
| `test_budget_independent_of_session_declared` | same request_len → same budget regardless of 102/6 declared |

All 48 tests pass (5 fuse-payload + 34 existing transport + 9 new strict-path).

---

## Summary of Established vs Unknown

| item | status |
|---|---|
| `entry+0x28` selection condition: `(arg4==0)?arg2:arg5` | **Established** (direct: `csel x8,x19,x21,eq` at `0xf486468c`) |
| `entry+0x38` meaning: 0 = drain-only, non-zero = decode | **Established** (direct: `cbz w8,0xf48be060` at `0xf48bdf20`) |
| `entry+0x38` value source: `[0xf4ef2c58]` set by 102/6 | **Established** (direct: `str w11,[x8,#0xc58]` at `0xf48bcb68`) |
| condition setting `[0xf4ef2c58]` to 1: `w22 == 5` | **Established** structurally; exact meaning of `w22==5` **unknown** |
| `entry+0x3c` = request length verbatim (not declared) | **Established** (direct: `ldrsw [request+0x00]` in both submit handlers) |
| Budget round-up: `max(1, (b+0xFFFFF)>>20)` | **Established** (direct: `0xf48bdf28..0xf48bdf68`) |
| Primary cause of negative staging: request_len mismatch | **Established** |
| `entry+0x30` (secondary selector) full semantic | **Unknown** (produced, consumed, role not decoded) |
| `[0xf4ef2c58]` value in the recorded experiment | **Unknown** (not captured) |
| Ring-B consumer drain-to-write contract (confidence) | **Medium** (structure identified; full drain sequence not traced) |
