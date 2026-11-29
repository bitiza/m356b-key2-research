# M35 (s5e8835) — Final V3 transport semantics

Static analysis only. Firmware `M356BXXU8DZE3`, `runtime = 0xf470f000 + file_offset`.
Companion: `M35_DECOMPRESSOR_IDENTIFICATION.md`,
`M35_V3_DECOMPRESSION_CALLGRAPH.md`, `model_odin_state.py`.

Note: the block loop lives in the worker spanning
`0xf48bde48..0xf48be58c`; the loop entry is `0xf48bdf40` (earlier drafts wrote
`0xf48bef40` for the same code — that is a different function).

## A. Output bounds in `0xf493511c`

### A.1 Arguments and derived bounds

```
0xf4935140  cbz x0 -> error          ; src NULL
0xf4935144  cbz w2 -> error          ; capacity 0
0xf4935148  add x25, x1, w2, sxtw    ; oend = dst + (int)capacity
0xf493514c  mov x21, x1              ; op   = dst
0xf4935150  sub x27, x25, #8         ; oend - 8
0xf4935154  sub x28, x25, #0x1a      ; oend - 0x1a
0xf4935158  sub x26, x25, #0xc       ; oend - 0xc
0xf4935160  str x0, [sp, #8]         ; saved src start (return value)
```

* destination start = `x1`
* destination end = `x1 + w2` (`w2` sign-extended)
* capacity = `w2`; it is the **only** output bound and is per call.

### A.2 Every output check

| site | check | consequence |
|---|---|---|
| `0xf49351b0` | `cmp x21,x28 ; b.hi` | literal pointer beyond `oend-0x1a` -> slow literal path |
| `0xf4935224` | `cmp x22,x27 ; b.hi 0xf49353d8` | `op+litlen` beyond `oend-8` -> tail/error |
| `0xf49352c4` | `cmp x21,x26 ; b.hi 0xf493536c` | match end beyond `oend-0xc` -> error |
| `0xf49353b0/3b4` | `sub x8,x25,#7` loop guard | final literal copy bounded by `oend-7` |
| `0xf49363d8` | `cmp x22,x25 ; b.eq` | exact end -> legitimate completion |

### A.3 Wild copies

The literal and match copies are 8-byte `memcpy` loops
(`0xf4935230..0xf493524c`, `0xf49352f0..0xf493530c`).  They may overshoot the
*logical* decoded length but not `oend`:

* literals are allowed only while `op+litlen <= oend-8`, so an 8-byte store
  rounding up stays `<= oend`,
* matches are allowed only while `match_end <= oend-0xc`, leaving room for the
  8-byte wild copy plus the 4-byte ending.

Therefore the decoder does **not** write past `dst+capacity`.

For very small capacities (< 0x1a) the derived guards fall *below* `dst`; the
`b.hi` conditions then route to the tail/error paths rather than performing
unchecked writes, so the property holds there too.

### A.4 Input vs output limits

* **Compressed-input limit: none inside the decoder.**  The function takes no
  compressed length (`x3` is never read).  A malformed stream can therefore
  over-*read* beyond the payload inside the 128 MB decode area; it cannot
  over-*write*.
* **Decompressed-output limit: `w2`.**  This is the only boundary the decoder
  enforces.
* **Frame-level input limit: `0x100000`** per block, enforced by the *caller*
  (`0xf48befe0 cmp w27,#0x100000 ; b.hi`), not by the decoder.

### A.5 Per-context boundaries

`w2` is passed per block; the context at `0xf4ef2e40` holds no output end.
The worker chooses it at `0xf48beff0..0xf48bf024`:

```
ldr w8,[x26,#0x30] ; if 0 -> w23 = 0x100000
ldr w8,[x26,#0x3c] ; else capacity = distance to the next 1 MB boundary
```

So each block is bounded either by a full 1 MB or by the remainder of the
current 1 MB page.  There is no cumulative destination limit, which means a
block *can* be placed past its intended slot if the caller's pointer is wrong —
the decoder only honours `dst+capacity`.

## B. Abort and flush semantics

### B.1 Error paths in the worker

| label | trigger | action |
|---|---|---|
| `0xf48be3c0` | received length `>= 0x1e00001` | log, then `b .` at `0xf48be3d8` (hang) |
| `0xf48be370` | block payload `> 0x100000` | log, fall to `0xf48be388`/`0xf48be38c`, then `0xf48be3a8` |
| `0xf48be38c` | LZ4 consumed `!=` header length | log, then `0xf48be3a8` |
| `0xf48be3a8` | shared error tail | `stp wzr,w23,[x1]`; `bl 0xf49364f0` (ring write of a 0-length entry); `b .` at `0xf48be3bc` |
| `0xf48be360` | input ring empty | `bl 0xf49365f4` (ring release), return |

Two of the error paths are **deliberate infinite loops** (`0xf48be3bc: b .`,
`0xf48be3d8: b .`).  A decode error therefore never returns to the chunk loop;
it wedges the producer thread (which also stops the USB side from re-arming).

### B.2 What survives an error

* Output produced **before** the failing block has already been handed to the
  output ring as `(pointer, length)` entries, so the consumer can still drain
  and write it.
* The **failing block's** output is never queued; the error tail queues a
  zero-length entry instead.
* The chunk loop `0xf48629d8` is the only caller of `blk_bwrite`; the decoder
  never calls it.  So writes happen **after** the decoder has queued a
  completed chunk, never mid-block.

### B.3 Why single-block staging succeeded but multi-block did not

Directly established: the block budget is `max(1, declared >> 20)`, and the
buffer past the supplied stream is zero-filled.  With a 33 MB declaration the
worker parses 33 blocks; after the real block(s) it reads a zero header, treats
it as an empty LZ4 block, fails, and hangs.  The first block was already queued
and was written; the rest were never produced.

Plausible but not proven: the exact point at which the consumer drains the ring
relative to the hang (the observed success of the first block requires that it
drains at least once).

Competing explanation: the receive layer may pass only the first payload to the
worker when the declared size does not match the delivered data.  Not
distinguished by the current evidence.

### B.4 State across re-initialisation

`0xf4863dbc` clears `0xf4c9bee8..0xf4c9bf20` (0x38 bytes) on command
completion.  A hang skips that path, so the session block, the receive offset
and the busy flag are left as they were — which is consistent with the observed
need for a power cycle after a failed transfer.

## C. Host cursor arithmetic

### C.1 Quantities

| quantity | source | notes |
|---|---|---|
| packet size | `[0xf49e52d0]`, cmd 100/5 | "packet data size is changed to %ld." |
| declared length | cmd 102/6 argument | stored at `0xf4c9bed8` |
| rounded total | `ceil(declared/packet)*packet` | `0xf4863a20` |
| session byte offset | `[0xf4c9bee0]` | `+= received` |
| max chunk | `min(packet, rounded - offset)` | receive worker |
| stored-block length | `hdr & 0x7fffffff` | input-side payload |
| compressed input length | same field, bit31 clear | compared to LZ4 consumed |
| decompressed length | implicit in the LZ4 stream | not carried in the header |
| block budget | `max(1, declared >> 20)` | `asr w8,w21,#0x14` |
| walk cursor | host-side `put_block` | 8-byte stored block declaring 1 MB |

### C.2 The walk

`put_block` sends a 4-byte header `(1MB | 0x80000000)` plus 4 pad bytes and then
`cmd 102/7`.  The decode buffer is zero-filled, so the stored block "produces"
1 MB of zeros and the output pointer advances by 1 MB.  That is the seek
mechanism the host uses to reach a high destination.

### C.3 Historical inconsistencies

| observation | mechanism (direct) | plausible | competing | missing |
|---|---|---|---|---|
| multi-block only honoured first | budget `declared>>20`; zero tail -> LZ4 error -> hang | queued block 1 is written, later ones never produced | receiver may drop the tail | ring drain timing |
| 4 MB packet broke next walk | packet size sets chunk and rounding; walk sessions round to packet | 8-byte `put_block` sessions then round to 4 MB, so offset accounting diverges | plain USB timeout | offset/rounded trace |
| 1 MB size inconsistent | packet size affects chunking/rounding only | host cursor model assumed a fixed packet | power-cycle confound | controlled repeat |
| declared vs output mismatch | header length is input-side; output implicit | earlier model assumed equality | none needed | none |

## D. Model and tests

`model_odin_state.py` implements: session rounding/chunking, block budget,
stored and LZ4 blocks, the per-block capacity, and abort reporting.
`test_model_odin_state.py` covers the required matrix (see file).  The v1 model
is preserved as `model_odin_state_v1.py`.

---

## E. Resolution of the two operational details

### E.1 Consumer-drain timing relative to the hang

New structure found (static):

* **Op dispatcher** at `0xf48bb620`: reads the op from the packet, subtracts 100,
  bounds-checks `<= 6`, and jumps through a 16-bit table at `0xf498fdc0`
  (base `0xf48bb648`).  Decoded: op 100 -> `0xf48bb648`, op 101 -> `0xf48bb670`,
  op 102 -> `0xf48bb680`, op 103 -> `0xf48bb690`, op 104 -> `0xf48bbdc8`,
  op 105 -> `0xf48bb70c`, op 106 -> `0xf48bb828`.
* **Op-100 sub dispatcher** at `0xf48bc2c4`: 16-bit table at `0xf498fdce`
  (base `0xf48bc328`), subs 0..12.
  * sub 5 starts at `0xf48bc604`; it validates the argument's high byte
    (`ubfx x8,x8,#0x18,#8; cbz`) and on success jumps to the shared path at
    `0xf48bc788`, which prints `"packet data size is changed to %ld."`
    (`0xf495e7ec`) and stores the 64-bit value to `[0xf49e52d0]`.
  * this confirms `cmd 100/5` is the packet-size command (the apparent overlap
    with sub 1 is shared code, not a mis-attribution).
* **Op-102 sub dispatcher** at `0xf48bc898`: bitmask dispatch, subs 0..7.
  `1<<sub` tested against `0x23` (0,1,5) -> `0xf48bca1c`, `0x44` (2,6) ->
  `0xf48bca94`, `0x88` (3,7) -> `0xf48bd91c`.

Producer/consumer separation:

* the decoder worker `0xf48bde48` runs on its own path; the flasher
  `0xf48629d8` is invoked from the command side (e.g. `mov w0,#0xd ;
  bl 0xf48629d8` at `0xf48211820`),
* the error tail (`0xf48be3a8`) **publishes an 8-byte `(0, w23)` entry** into
  ring B (`0xf4ef2dd0`) with `ring_write` and only then spins at `0xf48be3bc`.

Resolution:

* chunk output produced **before** the failing block is already in ring B and
  remains drainable by the consumer - the abort does **not** purge the queue,
* the failing block is never queued; instead a zero-length/zero-offset marker is
  published, so the consumer can distinguish "aborted" from "data",
* because the producer spins, anything the consumer needs must already be
  queued; there is no post-abort production.
* This resolves the timing question at the protocol level: the hand-off point
  is the `ring_write` immediately before the spin.  Exact OS scheduling (which
  thread drains first) is not decidable statically, but it cannot change the
  outcome: queued data is available, unqueued data is not.

### E.2 Packet-size / walk cursor interaction

The walk uses `put_block`, which is a 102/6 declaring **8 bytes** and sending 8
bytes, with a stored-block header that claims 1 MB.  Applying the recovered
arithmetic:

| packet | rounded (declared 8) | chunk | block budget (`8>>20`) |
|---|---|---|---|
| 1 MB | 1 MB | 8 | 1 (max(1,0)) |
| 4 MB | 4 MB | 8 | 1 (max(1,0)) |

So for the walk the block budget is 1 in both cases, and only the *rounded
total* changes.  The worker's completion test (`offset >= rounded`) is never
satisfied by an 8-byte submission in either case; therefore 102/7 must be
completing the session by its own argument (the declared length), not by the
worker's counter.

Conclusion:

* the packet size does **not** enter the block framing or the block budget;
  it only feeds `chunk = min(packet, remaining)` and
  `rounded = ceil(declared/packet)*packet`,
* consequently a 4 MB packet cannot break the walk through framing or budget
  arithmetic - the only remaining difference is the transfer/session state
  around a 4 MB bulk submission,
* the observed 4 MB failure was a lost `cmd 102/7` reply, i.e. an operational
  (USB/session) effect, not an arithmetic one.  Confidence: **medium** - the
  arithmetic exclusion is proven, the exact transport failure is not.

The 1 MB-size observations are explained the same way: packet size affects
chunking/rounding only, and the earlier inconsistencies were confounded by
power cycles.

### E.3 What this changes in the evidence matrix

* "4 MB packet breaks the following walk" moves from *unexplained* to
  *arithmetically excluded as a framing/budget effect; best explained by a lost
  reply* (medium).
* "consumer-drain timing" moves from *unknown* to *protocol-level resolved*:
  the abort publishes a marker and the queue is preserved (high for the
  mechanism, unspecified for scheduling).
