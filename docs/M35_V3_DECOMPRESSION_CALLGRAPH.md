# M35 (s5e8835) — V3 decompression call graph

Firmware `M356BXXU8DZE3`, LK image. `runtime = 0xf470f000 + file_offset`.
Function extents from prologue (`pacibsp` = `0xD503237F`) / epilogue
(`autibsp; ret` = `0xD50323FF; 0xD65F03C0`) scans.

## 1. Function map

| address | size | role | evidence |
|---|---|---|---|
| `0xf480fa64` | — | USB/ODIN receive callback | calls `0xf4863a88` |
| `0xf48629d8` | 0x900 | chunk/flash loop (op 102/7) | calls `blk_bwrite`, `0xf4864734` |
| `0xf4863a20` | 0x68 | receive-state init | divides by `[0xf49e52d0]` |
| `0xf4863a88` | 0x3f4 | receive worker | advances `[0xf4c9bee0]`, completes at `[0xf4c9bee8]` |
| `0xf4863dbc` | in above | completion | `memset(0xf4c9bee8,0,0x38)` |
| `0xf4864734` | 0x118 | cmd 102/6 handler | logs `compressed_download_init`, calls `0xf48be3dc` |
| `0xf48bd410` | — | calls `0xf4863a20` | state init |
| `0xf48bde48` | 0x594 | CD_SMP worker | sets flag, sleeps, block loop |
| `0xf48bdf40` | in above | block parser/decoder loop | header, memcpy/LZ4 |
| `0xf48be3dc` | 0x1b0 | decompression context init | mallocs, rings |
| `0xf493511c` | 0x31c | LZ4 block decode | token/offset/match |
| `0xf493544c` | 0x4c | u32 little-endian read | four `ldrb` + `bfi` |
| `0xf4935478` | 0x20 | LZ4 thunk | `b 0xf493511c` |
| `0xf4936470` | 0x68 | ring init | entry size / count / end |
| `0xf49364f0` | — | ring write (entry copy) | `ldr [x0,#0x30]` full check |
| `0xf49365f4` | — | ring release | decrements used |

## 2. Call edges (direct `bl` only)

```
0xf480fa64 (USB rx)  -> 0xf4863a88            receive worker
0xf4820824..0xf4823610 -> 0xf48629d8          op-102/7 style entry points
0xf48629d8           -> 0xf4864734            re-init after each chunk
0xf4863090           -> 0xf4864734            (inside 0xf48629d8)
0xf4864734           -> 0xf48be3dc            context init
0xf48bd410           -> 0xf4863a20            state init
0xf48bde48           -> 0xf48bdf40            block loop (fall-through)
0xf48be050           -> 0xf4935478 -> 0xf493511c   LZ4
0xf48bdfd8           -> 0xf493544c            header read
0xf48be4f4 / 0xf48be510 -> 0xf4936470         ring init
0xf48bd588 / d9a4 / dd74 / e194 / e274 / e3b8 -> 0xf49364f0   ring write
```

`0xf48bde48` has **no** direct `bl` caller: it is started through a function
pointer (the CD_SMP worker thread). `0xf493511c` likewise is reached only via
the thunk.

## 3. Data flow

```
host bulk packets
      |
      v
0xf480fa64 (USB rx)
      |
      v
0xf4863a88  receive worker
   state at 0xf4c9bed8:
     +0x00 declared total      +0x08 received offset
     +0x10 rounded total       +0x18 flag
     +0x3c op   +0x40 sub      +0x44 busy
     +0x48 cur ptr             +0x50 cur len
      |
      |  (data lands in the V3 input area, base 0x8_9001_0000)
      v
0xf48bde48 worker
   memcpy(0x8_9801_0000, received, len)        ; decode buffer
   blocks = max(1, (len + 0xFFFFF) >> 20)      ; round UP to 1 MiB blocks
   loop:
     hdr = u32le(0x8_9801_0000 + off)
     plen = hdr & 0x7fffffff
     if plen > 0x100000: error
     if hdr & 0x80000000:
         memcpy(0x8_9A01_0000 + opos, 0x8_9801_0000 + off + 4, plen)
         opos += plen
     else:
         consumed = LZ4(0x8_9801_0000 + off + 4, 0x8_9A01_0000 + opos, cap)
         if consumed != plen: error
         opos += decompressed_bytes
     off += plen + 4

   Note: both 0x8_9801_0000 (CPDN_CACHE input) and 0x8_9A01_0000 (intermediate
   decompression buffer) are identity-mapped physical DDR regions in EL1 MMU.
   Once decoded, the worker at 0xf48be208 performs a software memcpy from
   0x8_9A01_0000 to physical 0xc5000000 + walk (dlexec OUT_BASE in low DRAM;
   see KEY2_FUSE_ANALYSIS.md §40-§41).
      |
      v
0xf48629d8 chunk loop  -> blk_bwrite(dst, lun, sector, chunk)
      |
      v
0xf4864734 re-init (context + rings recreated)   [next chunk]
```

## 4. Global state

| address | role |
|---|---|
| `0xf4c9bed8` | receive session block (see above) |
| `0xf4ef2c70` | decompression-context active flag (bit 0) |
| `0xf4ef2e40` | decompression context (descriptor copy) |
| `0xf4ef2e18` | slot count (4) |
| `0xf4ef2e28` | ring A buffer pointer |
| `0xf4ef2e30` | ring B buffer pointer |
| `0xf4ef2e38` | slot table pointer |
| `0xf4ef2e98` | ring-A entry buffer (`malloc(0x40)`) |
| `0xf4ef2ea8` | ring-B output buffer (`malloc`) |
| `0xf4ef2d88` | ring-A lock/queue object |
| `0xf4ef2dd0` | ring-B completion event |
| `0xf4ef2c54` | copy-length override source (set by 102/6) |
| `0xf4ef2c58` | valid-flag source (set by 102/6) |
| `0xf49e52d0` | packet data size (cmd 100/5) |
| `0xf4c9b44c` | transfer mode (compared with 4) |

## 5. Contract summary

```
Frame  := Block*
Block  := u32le hdr, payload
hdr    := (1<<31 | n)  stored block, payload n bytes
        | n            LZ4 block, payload n compressed bytes
n      <= 0x100000        (hard limit, checked before dispatch)
input  : V3 area, decode copy at 0x8_9801_0000
output : 0x8_9A01_0000
budget : blocks = max(1, (request_len + 0xFFFFF) >> 20)   ; round UP to 1 MiB
LZ4    : x0=src, x1=dst, w2=output capacity -> consumed input bytes, -1 on error
```

## 6. Notes on confidence

* Function extents: high (pattern-scanned, individually checked).
* Edges: high for direct `bl`; the two pointer-invoked functions are labelled
  as such.
* Register-level contract of `0xf493511c`: high (return path at
  `0xf49363f8..0xf4936410` computes `src_end - src_start`).
* Ring B payload semantics: medium (ring init/write/release identified, but the
  consumer side of ring B was not fully decoded).

## 7. Worker error paths (added in the final review)

The block loop lives in the worker `0xf48bde48..0xf48be58c`; its entry is
`0xf48bdf40` (earlier drafts printed `0xf48bef40` for the same code - that is a
different function at `0xf48bef58..0xf48bf21c`).

```
0xf48bdf40  cmp w20, #0x1e00001      ; received length guard
            b.ge  0xf48be3c0         ; -> log, b .  (hang)

0xf48bdfe0  cmp w27, #0x100000       ; per-block payload guard
            b.hi  0xf48be370         ; -> log, f48be388/38c, f48be3a8

0xf48be054  cmp w0, w25              ; LZ4 consumed vs header
            b.ne  0xf48be38c         ; -> f48be3a8

0xf48be3a8  stp wzr, w23, [x1]       ; zero-length ring entry
0xf48be3b8  bl  0xf49364f0           ; ring_write
0xf48be3bc  b   .                    ; hang

0xf48be360  bl 0xf49365f4            ; ring_release (queue empty)
0xf48be368  b  0xf48bdee8            ; return

0xf48be3c0  log ; b 0xf48be3d8 ; 0xf48be3d8: b .   ; hang
```

Consequences:

* decode errors never return to the chunk loop; they wedge the producer,
* chunks queued before the failing block are still drained by the consumer,
* the failing block's output is not queued (a zero-length entry is queued),
* `blk_bwrite` is called only by the chunk loop `0xf48629d8`, never by the
  decoder.

## 8. Decoder output bounds (added in the final review)

`0xf493511c` derives, from `x1 = dst` and `w2 = capacity`:

```
oend   = dst + capacity
oend-8   (x27)  literal wild-copy guard     0xf4935224
oend-0x1a(x28)  literal fast-path guard     0xf49351b0
oend-0xc (x26)  match wild-copy guard       0xf49352c4
```

The decoder enforces no compressed-input bound (it takes no length and never
reads `x3`); the `0x100000` cap is a caller-side frame check.  Each call has its
own capacity; the context carries no global destination end.

## 9. Command dispatch tables (added in the resolution pass)

### 9.1 Op dispatch - `0xf48bb620`

```
ldr   w2,[sp]              ; op
sub   w8,w2,#0x64          ; op - 100
cmp   w8,#6 ; b.hi default
adrp  x9,0xf498f000 ; add x9,x9,#0xdc0
adr   x10,0xf48bb648
ldrh  w11,[x9,x8,lsl#1]
add   x10,x10,w11,lsl#2
br    x10
```

Decoded table (base `0xf48bb648`):

| op | handler |
|---|---|
| 100 | `0xf48bb648` |
| 101 | `0xf48bb670` |
| 102 | `0xf48bb680` |
| 103 | `0xf48bb690` |
| 104 | `0xf48bbdc8` |
| 105 | `0xf48bb70c` |
| 106 | `0xf48bb828` |

### 9.2 Op-100 sub dispatch - `0xf48bc2c4` (table `0xf498fdce`)

| sub | handler | note |
|---|---|---|
| 0 | `0xf48bc328` | |
| 1 | `0xf48bc748` | |
| 2 | `0xf48bc584` | |
| 3,4,6,12 | `0xf48bc808` | common return |
| 5 | `0xf48bc604` | **packet data size** (shared path `0xf48bc788`) |
| 7 | `0xf48bc680` | |
| 8 | `0xf48bc6bc` | |
| 9 | `0xf48bc6e0` | |
| 10 | `0xf48bc730` | |
| 11 | `0xf48bc674` | |

### 9.3 Op-102 sub dispatch - `0xf48bc898`

Bitmask dispatch on subs 0..7:

| mask | subs | handler |
|---|---|---|
| `0x23` | 0,1,5 | `0xf48bca1c` (copy/echo) |
| `0x44` | 2,6 | `0xf48bca94` -> `0xf48bcb20` (**102/6 init**: sets `0xf4ef2c54`/`0xf4ef2c58`) |
| `0x88` | 3,7 | `0xf48bc91c` -> `0xf48bc950` (**102/7 chunk**: submits to ring A) |

(The `0x88` handler was previously printed as `0xf48bd91c`; the correct address
is `0xf48bc91c`. See M35_CDSMP_RING_PRODUCER_ANALYSIS.md for the full producer
data-flow.)

The 102/6 handler (`0xf48bca94`) further branches on the declared size at
`0xf48bcb64` (`cmp w20,#0x2000001 ; b.lo`): **< 32 MiB** takes the
slot-allocator path (`0xf48645e0` -> `0xf48bccc0`) which hangs on this device;
**>= 32 MiB** takes the "big" path (`0xf48bcb74`) which fixes the source
pointer `[0xf4ef2a56]` to `0x880010000` and works. This is the root cause of the
staging ceiling (see KEY2_FUSE_ANALYSIS.md §39).

### 9.4 Producer / consumer

```
producer:  0xf48bde48 worker
             decode -> ring B entry (ptr,len)
             on error: entry (0, w23) via 0xf49364f0, then spin 0xf48be3bc

consumer:  0xf48629d8 flasher (called from the command side, e.g. 0xf48211820)
             drains ring B, calls blk_bwrite per chunk
```

The hand-off boundary is the `ring_write` before the spin: everything queued is
drainable, everything not queued is lost.
