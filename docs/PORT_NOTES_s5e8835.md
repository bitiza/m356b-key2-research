# s5e8835 (Galaxy M35 5G) — KEY2 port notes

Target image: `BL_M356BXXU8DZE3` → `sboot.bin`, 8,388,608 bytes,
md5 `0bd6995aab7001e5e8cfa4efea1ccd6c`.
Companion: A17 `BL_M356BXXU9EZJ2`, md5 `e4a6ae6f1112bd86e50f525dac7c0489`.

All file offsets below are relative to `sboot.bin`. Runtime address =
`0xf470f000 + file_offset` (see §1). Conversion used throughout:

```
runtime = 0xf470f000 + file_offset
```

---

## 1. Load base — SOLVED

Two independent bases appeared in the image (allowlist tables vs. a trace-event
table), so the base was measured statistically instead of assumed.

Method: take every 8-byte word whose value is in `0xf4700000..0xf4a00000`, and
count how many point at the start of a printable NUL-terminated string under
each candidate base.

| Candidate | DZE3 matches | ZJ2 matches |
|---|---|---|
| **0xf470f000** | **3528** | **3537** |
| 0xf4774000 | 22 | 36 |
| 0xf4733000 | 58 | – |
| 0xf4729000 | – | 50 |
| 0xf4800000 | 0 | 1 |

Conclusion: the image is linked/loaded with `L - P = 0xf470f000`, and the
trace-event table at file `0x292ab8` is an outlier (its entries resolve with
`0xf4774000`; it is either relocated at runtime or not a raw pointer table).
Everything else — including the signature allowlist that must work for
Samsung's own flashing — uses `0xf470f000`.

Reproduce with `work/lk.py` (`Img.base`) or the snippet in §8.

---

## 2. Container layout

The file is an AVB image:

* payload: `0x0 .. 0x5d1330` (`original_image_size` from the AVB footer)
* vbmeta: `0x5d2000 .. 0x654000` (`vbmeta_size 0x84000`)
* `0x654000 .. 0x800000`: zero padding
* AVB footer at `0x7fffc0` (`"AVBf"`, version 1, original size `0x5d1330`)

Inside the payload:

| Part | Offset | Evidence |
|---|---|---|
| epbl / header | `0x0 .. 0x13000` | `"head"` header at 0x0, AArch32 code |
| bl2 | `0x13000 .. 0x8b000` | AArch32 code at both ends |
| pad | `0x8b000 .. 0xe9000` | |
| dpm | `0xe9000 .. 0xeb000` | zeros in this build |
| pad | `0xeb000 .. 0xed000` | |
| **lk** | **`0xed000 .. 0x4ed000`** | FDT magic `d00dfeed` at `0xed000`; AArch64 code from `0xf1000` |
| el3_mon / TEE | `0x4ed000 .. 0x54d000` | `"v2.6(release):HEC1-240827-Android13-5.15-PT72590-s5e8835-1-g314c52296"` at `0x4f122e` |
| tail | `0x54d000 .. 0x5d1330` | CodeSigner metadata at `0x5d1020` |

The part offsets match the s5e8825 profile in `signer/layout.py` exactly
(`epbl 0x0`, `bl2 0x13000`, `dpm 0xe9000`, `lk 0xed000`, `el3_mon 0x4ed000`),
which is a strong hint that an `s5e8835` layout entry can be written by copying
the s5e8825 one and only changing the signing inputs.

One structural difference: a single `SignerVer03` record exists for the whole
payload (image name `"sboot.bin"`, firmware `M356BXXU8DZE3`, product
`SM-M356B_SWA_INS_EKEY0`, keyset `SRPXA30A008`), whereas the s5e8825 profile
signs each part separately (`epbl/bl2/lk/el3_mon`). Re-signing therefore needs a
new profile, not just new keys.

### 2.1 BSS

LK's BSS descriptor triple sits at file `0xf1030` (`0x23030` into the LK
part, which starts at `0xed000`):

```
0xf4c3c000, 0xf4c3c000, 0xf5079908
```

So LK's BSS spans `0xf4c3c000 .. 0xf5079908`. Note this overlaps the
`sboot,rmem` reservation (`0xf4800000 + 0x1800000`): those `sboot,*` entries are
carve-outs handed to the next stage, not LK's own map.

---

## 3. Download-mode protocol (LOKE / Odin)

### 3.1 Packet assembly

`process_dn_rx` — file `0x154a88`, runtime `0xf4863a88` — receives USB data,
handles the text handshake (`ODIN`, `LOKE`, `SODSTART`, `SODTEST`, `SECCMD`,
`AT+ENGMODES`, `@#AuToTEst@#`, `FPGM`, `PROMPT`, `DVIF`), and assembles
`0x400`-byte command packets. A full packet is dispatched to
`process_packet` at file `0x154c88` (call site).

### 3.2 Dispatcher

`FUN_001ac5e0` (`process_packet`) — file `0x1ac5e0`, runtime `0xf48bb5e0`:

```c
switch (pkt[0]) {
  case 100: FUN_001ad2c4(&pkt); break;   /* setup / session     */
  case 101: FUN_001ae070(&pkt); break;   /* PIT read / upload   */
  case 102: FUN_001ad898(&pkt); break;   /* file data           */
  case 103: ...                          /* protocol change     */
  case 104: ...                          /* probe / reset       */
  case 105: ...                          /* devinfo             */
  case 106: ...                          /* dynamic partitions  */
}
```

### 3.3 Session object

`FUN_001ac0e4` returns `&DAT_007e3a0e` — file `0x7e3a0e`,
runtime `0xf4ef2a0e`.

| Field | Offset | Runtime | Meaning |
|---|---|---|---|
| state | `+0x04` | `0xf4ef2a12` | 0 = text/idle, 1 = binary |
| packet size | `+0x0c` | `0xf4ef2a1a` | set by cmd 100/5 |
| value | `+0x14` | `0xf4ef2a22` | 8 bytes assembled from cmd 100/2 packet (used as total size for the progress bar) |
| counter | `+0x1c` | `0xf4ef2a2a` | bytes flashed so far |
| buf A | `+0x38` | `0xf4ef2a46` | `malloc(0x2000)`, PIT buffer |
| buf B | `+0x40` | `0xf4ef2a4e` | `malloc(8)`, 8-byte reply buffer |
| dest | `+0x48` | `0xf4ef2a56` | RX/flash destination, chosen by the device |

Helpers:

* `FUN_001ac0f8(op, ret)` — writes op/ret into `*(session+0x40)` and sends 8
  bytes. **No callback field**: unlike s5e8825 the reply object is a plain
  8-byte heap buffer, so the "overwrite the Odin reply callback" step has no
  direct equivalent here.
* `FUN_00154a20(x0, dst, size)` / `FUN_001ac2b0(dst, size)` — set up the bulk
  RX destination (`dst` is device-chosen in every handler).
* `FUN_001008bc(ptr, len)` — USB TX.
* `FUN_001ac0f8` is also how every command replies.

### 3.4 Command 102 (file data)

`FUN_001ad898` — file `0x1ad898`, runtime `0xf48bc898`. Sub-command mask:

* `sub ∈ {0,1,5}` → copies packet fields into the session (`+0x04..+0x07`).
* `sub ∈ {2,6}` → start transfer. `size = pkt[2]`, must be `< 0x9800001`.
  Destination is device-chosen:
  * `size < 0x2000001` → `FUN_001555e0()`
  * else → `0x880010000`
  stored at `session+0x48`; then `FUN_001ac2b0(dst, size)`.
* `sub ∈ {3,7}` → commit. `pkt[2]` selects:
  * `1` → `FUN_001ac3cc(session_dest, &pkt[3])` → `FUN_00155610(name, dest,
    len, ...)`
  * `0` → `FUN_001ac310(session_dest, &pkt[3])` → `FUN_00155610(...)`
* anything else → error.

`FUN_00155610` — file `0x155610` — then either submits to the v3 SMP queue
(`FUN_001aed30`) when SMP is up, or calls `FUN_00176688` (direct flash).

**No host-controlled write destination exists in 100/101/102.** The packet's
pointer-looking fields are partition ids / sizes; the buffers are picked by the
device. The A55 issue #17 "session setter" model does not reproduce here.

The commit path stages the payload at `0xc5000000` (`0x1adea0..0x1adf00`):

```
cmp  w21, #0x7000000      ; staged size limit
b.hi error
x0 = 0xc5000000 (+offset) ; destination
x2 = w21                  ; size
bl   memcpy
```

and the PIT upload (cmd 101/0) is bound-checked too (`size - 1 < 0x2000`).

### 3.5 The SOD path is bounded

The text path for `SODSTART`/`SODTEST` copies
`(pkt[8] * 0x10) + 0x20` bytes into a freshly `malloc(0x400)` buffer, but only
after `if (pkt[8] < 0x3f)`. The compare is at file `0x154f64`
(`cmp w1, #0x3f`); the copy is at `0x1550e4`
(`x2 = (x1 << 4) + 0x20`). Maximum is `62*16+0x20 = 0x400`, i.e. exactly the
buffer size. The missing-bound-check claim from issue #17 does **not** apply to
this build.

---

## 4. v3 SMP download / decompression

Registration (both at file offsets):

| | |
|---|---|
| `compressed_download_init` | `0x155734` |
| input buffers | `0x890010000` (size `0x8000000`), `0x89e010000` (size `0x7e00000`) |
| slot geometry | total `0x8000000`, slot `0x2000000` → 4 × 32 MiB |
| `parallel_download_init` | `0x1554e8` |
| parallel geometry | base `0xce800000`, total `0x7e00000`, slot `0x1e00000` |
| SMP worker thread | `0x1aee48` |
| `blk_bread` / `blk_bwrite` | `0x1382f4` / `0x1384f0` (vtable `+0xa8` / `+0xb0`) |
| `em_crypto_sha256` wrapper | `0x155d68` |

### 4.1 Block loop

Inside the worker (`0x1aee48`), at file `0x1aef88 .. 0x1af058`:

```
input  base = 0x898010000        (8_9801_0000)
output base = 0x89a010000        (8_9a01_0000)

hdr  = *(u32 *)(input + x20)
size = hdr & 0x7fffffff
if (size > 0x100000) reject
if (hdr & 0x80000000)          ; stored block
     memcpy(output + x22, input + x20 + 4, size)
else                           ; compressed block
     n = decompress(output + x22, input + x20 + 4, min(size, 0x100000))
     if (n != hdr) error
x22 += size
x20 += size + 4
```

Job context pointer: `*(0xf4f57e98)` → runtime `*(0xf4ef2e98)`; fields
`+0x20/+0x28` = source pointer/length, `+0x30` flag, `+0x38` pending flag,
`+0x3c` total size (must stay `< 0x1e00000`).

The `0x80000000` "stored block" flag with a 4-byte body is the same construct
the s5e8825 exploit calls `put_comp`, and it does produce a
length-controlled copy out of the 8-byte job buffer.

It does **not** give the s5e8825 walk, for two measured reasons:

* `x22` (the output cursor) is reset per job: `mov x22, xzr` at `0x1aef78`.
* the only "carried" field, `[ctx+0x3c]`, is read-only inside the worker
  (`0x1aef24`, `0x1af000`) and must be `< 0x1e00000` (30 MB). It is written by
  the submitter, not accumulated by the worker.

So the output is confined to `0x89a010000 .. +30 MB` per job. Hook 4 is not
reachable this way.

---

## 5. Code-execution targets (for when a write is found)

Four writable function pointers are called indirectly in the download path.

Display hooks, from file `0x1539d8` (runtime `0xf48629d8`):

| Global | File | Runtime | Call site |
|---|---|---|---|
| hook 1 | `0x58cab8` | `0xf4c9bab8` | `0x153a30` `blr x8` |
| hook 2 | `0x58cac0` | `0xf4c9bac0` | `0x153a40` `blr x8` |
| hook 3 | `0x58cac8` | `0xf4c9bac8` | `0x153c1c` `blr x8` |

SMP job callback, called at the end of every decompression job:

| Global | File | Runtime | Call site |
|---|---|---|---|
| hook 4 | `0x7e3e80` | `0xf4ef2e80` | `0x1af29c` `blr x9` |

USB send trampolines (found while assessing `ivoszbg/s5e99x5-dlexec`):

| Global | Runtime | Use |
|---|---|---|
| hook 5 | `0xf4c40fa0` | `FUN_001008bc` loads it and `br x2` — every reply/PIT chunk send |
| hook 6 | `0xf4c40fa8` | same via `FUN_001008d0` |

Both are initialised at boot by `FUN_001008e4` to the USB TX functions. Hook 5 is
the closest M35 analogue of dlexec's `replyDispat` (`0xf4c738a0`): overwrite it
and any reply — including the deliberate op 101 sub 9 error — jumps to the new
address with `x0 = buffer`, `x1 = len`.

Hook 4 is the most attractive target — no screen update needed, the next
`put_comp`-style job reaches it. Its writer was not located by direct
`adrp` reference (it is probably initialised through a computed struct base).

All three live in LK BSS (writable), are registered by the function just
before (`0x1539b4`/`0x1539c8` store `x0`/`x2`), and are re-entered from many
callers (`0x111824`, `0x112e94`, `0x1143xx`…) — i.e. on screen updates during
download. Redirecting one of them is a clean code-exec path *if* an arbitrary
write exists. There are 1117 `blr` in the LK code region, so this is not the
only option, just the closest to the download path.

---

## 5.1 Audit log — surfaces checked, all bounded

| Surface | Result |
|---|---|
| `check_signature` allowlist | fails open by design (leg 1) — not a memory write |
| `_pit_flash_binary` (0x174eb4) | size/partition validated before write |
| SOD text path | `cmp w1,#0x3f` at `0x154f64`, max `0x400` into `0x400` |
| PIT generation (0x140dd8) | builds a PIT from partition info; no host buffer |
| cmd 102 commit | stages at `0xc5000000`, `0x7000000` cap (`0x1adea0`) |
| cmd 101 upload | `size - 1 < 0x2000` into a `0x2000` buffer |
| SMP worker output | fixed `0x89a010000`, reset per job, 30 MB cap |
| PROMPT / AT text paths | `strnlen` gate, `malloc(0x400)`, final `memset(src,0,len)` on the caller's own buffer |
| cmd 103/104/105/106 | protocol switch / no-op / fixed 500-byte devinfo / DDP display only |

No host-controlled destination and no unchecked length was found in any of
these. The M35 download path is noticeably tighter than the s5e8825 one the
public exploit targets.

### 5.2 Boot-logo decoder audit

The decoder was the last unauthenticated pre-AVB parser, so it was checked too.

* **Input is bounded.** `drawimg` allocates `malloc(0x100000)`, zeroes it,
  and calls `find_param_file(name, buf, 0x100000)`; that function rejects a
  member whose tar-declared size is greater than the capacity
  (`if (capacity != 0 && capacity < size) return 0`). So the biggest member
  the decoder can receive is exactly 1 MiB.
* **The library is stock libjpeg-turbo.** The error strings include the full
  set of upstream validations: `Bogus sampling factors`,
  `Sampling factors too large for interleaved scan`, `Too many color
  components`, `Invalid component ID %d in SOS`, `Unsupported JPEG data
  precision %d`, `Bogus DQT/DHT index`, `Invalid SOS parameters for sequential
  JPEG`, `Huffman code size table overflow`. Nothing was stripped.
* **Only the output bound is missing** — the defect already documented in the
  main report (leg 2).

The `stride * row` destination is computed with a 32-bit `mul w8, w9, w8`, so a
huge height wraps the *offset* modulo 2^32; the destination stays in
`0xfb600000 .. 0xfb600000 + 0xffffffff` and cannot be moved to LK memory. No
other unchecked index or length was found in the decoder.

Conclusion: the decoder gives the confirmed OOB write above `0xfb600000`, and
the fuzzing harness found a second, separate defect — the SOS component-count
OOB write caused by a returning `error_exit`
(`work/BUG_M35_JPEG_SOS_OOB.md`). That one corrupts the bootloader stack with
heap pointers; it does not yet yield attacker-chosen values.

## 5.3 Cross-check with the public s5e8835/8845 work (issue #8 / #14)

Gabriel2392/SVE-2026-3546 issue #8 collects `sboot.bin` probes from several
Exynos 1280/1330/1380/1480 devices (X510, A26, A35, A54) and issue #14 covers
the A55 (s5e8845). They independently confirm the framing used here:

* **LK slice `0xf1000`, load base `0xf4800000`** — i.e. `runtime = 0xf470f000 + file_offset`, exactly the mapping measured in §1.
* **Download buffers byte-identical**: `parallel = (0xCE800000, 0x7E00000, 0x1E00000)`, `compressed = (0x890010000, 0x8000000, 0x2000000)`, 4 slots of 32 MB.
* On M356B DZE3 the patched resolver gives the same two PASS rows, and fails
  `comp_output`, `Odin setter/reply`, `screen_fns`, `sha256_fn` — the same five
  rows every s5e8835/8845 build fails.

The issue's explanation of the failures matches what was found here
independently:

* **Odin setter/reply** — "the second global is a buffer pointer, not a function
  pointer; there is no BLR through a global anywhere in the reply path."
  On M35: the session's reply buffer is a `malloc(8)` at `+0x40`, sent by a
  direct call to `FUN_001008bc`.
* **`comp_output`** — comment #16 says that on s5e8845 the compressed output
  base is not a `MOVZ` but a global written by the op-100 handler as
  `DAT = *(u64 *)(packet + 0xc)`, i.e. host-controlled.

### 5.4 That last claim does not transfer to M356B

The analogous op-100 write on M35 is real and host-controlled, but it is a
**size, not a pointer**:

```
1ad5b0  strb w13,[x0,#0x14]!      ; session+0x14 = *(u64 *)(packet + 8)
...                                ; byte-assembled little-endian
1adbe0  ldrb w1,[x20,#0x14]!       ; reload the u64 (progress total)
1adc68  add  x0, x14, x21          ; counter (session+0x1c) += total
```

`session+0x14` is read only at `0x1adbe0`, and the result is passed to the
progress-bar routine `FUN_0013d9d0(offset, total)`. It never reaches a
memcpy/pointer. The decompression output base stays the literal
`0x89a010000` in the SMP worker (`0x1aef98`), and `session+0x48` (the actual
receive/flash buffer) is chosen by the device from the transfer size.

So the s5e8845 host-controlled-output idea has no M35 equivalent as written;
the walk remains confined to `0x89a010000 .. +30 MB`.

### 5.5 Two useful port parameters from issue #14

* `BLK_SHIFT = 12` — block unit is 4096 B, derived from PIT geometry
  (`BOOTLOADER_A = 1645 blocks`). Consistent with the M35 PIT (`UP_PARAM`
  2048 × 4096 = 8 MiB).
* `blk_bread_device(buf, dev, start_block, count, dev_type)` takes **five**
  arguments on this family and only `dev_type == 5` opens `sd0`;
  `blk_bwrite` sits at `+0x130` from the read entry and takes four.

Also noted there, and relevant as a negative result: a second handler family
(`usbd3_rdx_process`, `is_storage_dump`, `DaTaXfEr`) builds a DMA descriptor
from a host address and length, but its states (EDL / Boot Shell / BL
exception) are gated by a Samsung EDL token on this firmware. Not a usable
primitive without that token.

### 5.6 M356B probe result

`M356B_probe.md` contains the full nine-row probe for this build in the same
format as `yuki493/s5e8835-sboot-probe`, including manual resolutions for the
rows that repo lists as remaining work (`comp_output`, `send_info`, and the
SHA-256 table). Summary: 5 PASS / 4 FAIL, LK slice `0xf1000`, base
`0xf4800000`, BSS `0xf4c3c000..0xf5079908` (identical to the A35), block
wrappers at `0xf48472f8` / `0xf48474f4`.

## 6. What is missing (in order)

1. **A write primitive — not found.** Every path checked is bounded:
   * the reply object is a plain `malloc(8)` with no callback (§3.3);
   * the SOD copy checks `0x3f` (§3.5);
   * the commit path stages at `0xc5000000` with a `0x7000000` cap (§3.4);
   * the SMP output is fixed to `0x89a010000` and reset per job (§4.1).

   The s5e8825 primitive therefore has no M35 equivalent in the code read so
   far. Finding one needs a different surface: the direct-flash parser
   (`FUN_00176688`), the ODIN/FOTA path, the PIT parser (`0x140dd8`), or the
   USB descriptor/gadget layer. None of that has been audited yet.
2. **Trigger for a hook.** Hooks 1–3 fire on screen updates; hook 4 fires at
   the end of every SMP job. Any write primitive is enough to reach one of
   them; none exists yet.
3. **Re-signing.** A single ST2 signature covers the whole payload (§2), and
   `signer/layout.py` has no `s5e8835` profile. `sign_bl.py` needs a new layout
   entry and the whole-image signing path, not the per-part one.
4. **Fuse step.** `henr1kas/Exynos` covers s5e8890/9810/9840/9945; nothing for
   s5e8835. The OTP/fuse addresses and the SMC used by the fuse payload are
   unknown for this SoC.

None of 1–4 is safe to guess. A wrong fuse is irreversible.

---

## 7. Files

```
work/lk.py                     image helper (base detection, xrefs, disasm)
work/port/offsets_s5e8835.py   confirmed constants
work/decomp_*.c                Ghidra decompiler output used above
work/ghidra/                   Ghidra project (imported at base 0)
```

## 8. Reproduce the base measurement

```python
import struct
d = open("sboot.bin","rb").read(); n = len(d)
def is_str(fo):
    if not (0 <= fo < n-4) or (fo and d[fo-1]): return False
    e = d.find(b"\0", fo, fo+64)
    return e > 0 and e-fo >= 4 and all(0x20 <= c < 0x7f for c in d[fo:e])
words = [struct.unpack_from("<Q", d, o)[0] for o in range(0, n-8, 8)]
words = [v for v in words if 0xf4700000 <= v <= 0xf4a00000]
print(sum(1 for v in words if is_str(v-0xf470f000)))   # -> 3528 (DZE3)
```
