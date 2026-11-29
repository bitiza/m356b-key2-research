# M35 (s5e8835) — V3 decompression core: identification

Firmware: `M356BXXU8DZE3` (BL / LK), file `m35_bl_full/sboot.bin`,
`runtime = 0xf470f000 + file_offset`, LK base `0xf4800000`.

All results below come from disassembly of the image. No device interaction.

## 1. Executive summary

The V3 "compressed download" path is a **frame of LZ4 blocks**, not LZMA,
zlib or a bespoke codec:

| element | value |
|---|---|
| frame header | 4 bytes, little-endian |
| header bit 31 | 0 = LZ4-compressed block, 1 = stored (raw) block |
| header bits 30:0 | payload length **in the input stream** |
| max payload | `0x100000` (1 MB) — hard check |
| decompressor | `0xf493511c` (LZ4 block decode), thunk `0xf4935478` |
| decompressor args | `x0` src, `x1` dst, `w2` output capacity |
| decompressor return | **input bytes consumed**, or `-1` on error |
| input staging base | `0x8_9801_0000` |
| output base | `0x8_9A01_0000` |
| block count | `declared_len >> 20` (from the 102/6 argument) |

The earlier attribution of `0xf4885688` as the decompressor was **wrong**; that
function is the partition-write/error path (`"Write %s Partition"`,
`pit_flash_binary`).

## 2. Investigation A — initialisation routine `0xf48be3dc`

Boundaries: `0xf48be3dc .. 0xf48be58c` (0x1B0 bytes), prologue `pacibsp` +
`stp x29,x30,[sp,#-0x50]!`.

### 2.1 Signature and returns

`int cd_init(const struct desc *d)` — `x0` points at a 0x50-byte descriptor.

Return values recovered from the code:

| value | condition |
|---|---|
| 0 | success |
| 2 | already initialised (`[0xf4ef2c70] & 1`) |
| 5 | slot count < 2 |
| 0xc | allocation failure |
| 4 | ring/worker setup failure |

### 2.2 Descriptor layout (built by `0xf4864734`)

| off | value observed | meaning |
|---|---|---|
| 0x00 | `0x8_9001_0000` | V3 input base |
| 0x08 | `0x800_0000` | input total (128 MB) |
| 0x10 | `0x40` | ring A entry size |
| 0x18 | `8` | ring B entry size |
| 0x20 | `0x200_0000` | slot size (32 MB) |
| 0x28 | `8` | reserved |
| 0x30 | `0xf4864404` | callback (partition write) |
| 0x38 | `0xf48644a4` | callback |
| 0x40 | `0xf4864370` | callback (get pointer) |
| 0x48 | `0xf4864224` | callback (get field) |

### 2.3 What the init does (register-level)

```
0xf48be3fc  ldrb w8,[0xf4ef2c70] ; tbz w8,#0 -> continue   (already-active guard)
0xf48be40c  ldp x9,x10,[x0,#0x30]  ; ctx = 0xf4ef2e40
0xf48be418  ldp x21,x20,[x0,#0x10] ; x21 = 0x40, x20 = 8
0xf48be420  ldp x13,x19,[x0]       ; x13 = 0x890010000, x19 = 0x8000000
0xf48be428  ldp x23,x9,[x0,#0x20]  ; x23 = 0x2000000
0xf48be434  stp x13,x19,[x8]       ; ctx+0x00 / +0x08
0xf48be43c  stp x21,x20,[x8,#0x10] ; ctx+0x10 / +0x18
0xf48be438  stp x23,x9,[x8,#0x20]  ; ctx+0x20 / +0x28
0xf48be440  bl  0xf48505b0         ; malloc(x21 = 0x40)
0xf48be448  str x0,[0xf4ef2e98]    ; ctx+0x58  input scratch
0xf48be450  bl  0xf48505b0         ; malloc(x20 = 8)
0xf48be458  str x0,[0xf4ef2ea8]    ; ctx+0x68  output scratch
0xf48be45c  udiv x19,x19,x23       ; n = 128 MB / 32 MB = 4 slots
0xf48be47c  cmp w19,#2 ; b.ge     ; requires >= 2 slots
0xf48be4a4  str w19,[0xf4ef2e18]   ; slot count
0xf48be4a8  bl  malloc(n*0x18)     ; [0xf4ef2e38] slot table
0xf48be4b8  bl  malloc(0x40*n)     ; [0xf4ef2e28] ring A buffer
0xf48be4c8  bl  malloc(8*n)        ; [0xf4ef2e30] ring B buffer
```

Two ring queues are then initialised by `0xf4936470`:

* `0xf4ef2d88`: entry 0x40, count 4, buffer `[0xf4ef2e28]`
* `0xf4ef2dd0`: entry 8, count 4, buffer `[0xf4ef2e30]`

`0xf4936470` is a ring init, verified by its body:

```
mul  w8,w3,w1                  ; entry_size * count
add  x8,x2,w8,sxtw             ; end = base + span
stp  w3,w1,[x0,#0x28]          ; entry size, count
stp  x2,x2,[x0]                ; read ptr = write ptr = base
stp  x2,x2,[x0,#0x10]          ; wrap ptr, ...
str  x8,[x0,#0x20]             ; end
str  wzr,[x0,#0x30]            ; used counter
```

So the init creates a **new decompression context per command-102/6** and resets
all cursors/rings. There is no reuse across transfers.

## 3. Investigation B — the processing core

### 3.1 Frame parser — inside the worker `0xf48bde48`

`0xf48bdf40` (entry after the copy-in):

```
0xf48bdf50  ldp x1,x2,[x26,#0x20]     ; received ptr / length
0xf48bdf54  memcpy(0x8_9801_0000, x1, x2)   ; move into the decode buffer
0xf48bdf68  asr w8,w21,#0x14          ; block budget = round_up(len,1MiB) >> 20
0xf48bdf80  csinc w24,w8,wzr,gt       ; w24 = max(1, blocks)
   loop:
0xf48bdfd4  add x0, 0x8_9801_0000, x20
0xf48bdfd8  bl  0xf493544c            ; u32 LE header
0xf48bdfdc  and w27,w0,#0x7fffffff    ; len = header & ~0x80000000
0xf48bdfe0  cmp w27,#0x100000         ; *** 1 MB hard limit ***
0xf48bdfe4  b.hi error
0xf48bdfec  tbnz w0,#0x1f, stored     ; bit 31 = stored flag
0xf48be050  bl  0xf4935478            ; LZ4(src+4, dst, capacity)
0xf48be054  cmp w0,w25                ; consumed input == header len
0xf48bdfac  bl  memcpy                ; stored path
0xf48bdfb4  add w8,w25,#4             ; advance input by len + 4
0xf48bdfb8  add x22,x23,x22           ; advance output
```

### 3.2 Stored vs compressed

* **stored (bit 31 set)**: `memcpy(out, in+off+4, len)`; the output advances by
  `len`.
* **compressed (bit 31 clear)**: `LZ4(in+off+4, out, capacity)`; the return is
  the *input* bytes consumed and must equal `len`; the output advance is the
  decompressed size produced by LZ4.

So `len` is always the **input-side payload length**; the decompressed size is
implicit in the LZ4 stream.

### 3.3 The codec — `0xf493511c` (0x31C bytes)

Thunk `0xf4935478` (`pacibsp; autibsp; b 0xf493511c`), single caller
`0xf48be050`.

Signature: `x0` source, `x1` destination, `w2` output capacity. No compressed
size is passed; the decoder trusts the stream and bounds-checks against
`dst+capacity` (`sub x27,x25,#8`, `sub x28,x25,#0x1a`, `sub x26,x25,#0xc`).

Decisive LZ4 idioms in the body:

```
0xf49351a0  ldrb w19,[x20],#1      ; token
0xf49351a8  lsr  x23,x19,#4        ; literal length
0xf49351fc  cmp  w23,#0xf          ; 0xF -> extension bytes
0xf4935208  ldrb w9,[x20],#1       ;   add 255 per byte
0xf49351cc  ldrb w10,[x9,#1]       ; 2-byte little-endian match offset
0xf49351d8  and  x24,x19,#0xf      ; match length
0xf49351e8  sub  x21,x22,x8        ; match pointer = out - offset
0xf4935230  mov  w2,#8 ; memcpy    ; 8-byte wild copy
0xf493526c  cmp  x24,#0xf          ; match-length extension
```

That is `LZ4_decompress_generic` without the size-guard variant. Return:

```
0xf49363f8  mov x0,x21 ; mov x1,x20 ; mov x2,x23 ; bl 0xf485b920  (tail copy)
0xf4936408  ldr x9,[sp,#8]     ; source start
0xf493640c  add w8,w20,w23
0xf4936410  sub w0,w8,w9       ; consumed = (src + remaining) - src_start
```

i.e. the decoder returns the number of **input** bytes it consumed.

### 3.4 Format selection

There is no per-transfer codec selector. The only choice is per block, from
header bit 31 (stored vs LZ4). The init callbacks
(`0xf4864404/4334/4370/4224`) are partition-write / field accessors, not codec
selection.

## 4. Investigation C — session lifecycle

```
cmd 102/6  -> 0xf4864734 (handler)
              0xf4864750..0xf4864760  log "compressed_download_init"
              0xf48647e4              bl 0xf48be3dc      <- context + rings created
                                        returns 0 / 2 / 5 / 0xc
cmd 102/7  -> 0xf48629d8 (loop)
              0xf4863030..0xf4863064  parse PIT entry, blk_bwrite(chunk)
              0xf4863074              ldr w8,[0xf4c9b44c]; cmp #4   (transfer mode)
              0xf4863090              bl 0xf4864734      <- re-init per chunk
```

Therefore:

* the decompression context is created **once per 102/6**, i.e. **once per
  chunk**, not once per whole image,
* the per-chunk loop re-initialises it immediately after writing the chunk,
* the receive accounting (`0xf4c9bed8` block) is cleared at completion
  (`memset(0xf4c9bee8,0,0x38)` at `0xf4863dbc`),
* nothing survives between chunks except the host-visible PIT/destination
  state; the decompressor cursors are recreated each time.

## 5. Why the previous attribution was wrong

| claim | verdict |
|---|---|
| `0xf4885688` = decompressor | **wrong**; it logs `"Write %s Partition"` and calls `pit_flash_binary`; used by the partition-write callback |
| codec = LZMA/zlib | **wrong**; no such library strings exist, and the decode loop is unambiguously LZ4 |
| `0x80000000` = arbitrary framing bit | **wrong**; it is the stored-block flag, bit 31 |

## 6. What is established vs open

Established (direct disassembly):

* LZ4 block decoding, with the exact call contract and return value.
* header layout and the 1 MB per-block payload limit.
* context creation per 102/6, rings and slot count.
* block budget derived from `declared_len >> 20`.

Open (needs more work):

* the exact output-capacity derivation for blocks beyond the first
  (`[x26+0x3c]` page-remainder logic at `0xf48bf000..0xf48bf024`) is only
  partially reconstructed,
* how the worker's output buffer is handed to `blk_bwrite` (the ring-B
  descriptor contents were not fully decoded),
* whether the worker flushes partially decoded output when a later block fails.
