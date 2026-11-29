# SM-M356B probe result — fifth s5e8835 data point

Same nine-row exercise as `yuki493/s5e8835-sboot-probe`, run on the Galaxy M35 5G
image in this workspace. Static only.

| | |
|---|---|
| Model | SM-M356B (Galaxy M35 5G) |
| Build | `M356BXXU8DZE3` / PDA `BP4A.251205.006.M356BXXU8DZE3` |
| SPL | May 2026 BL (`2026-05-13`) |
| `sboot.bin` | `0x800000`, md5 `0bd6995aab7001e5e8cfa4efea1ccd6c`, sha256 `5e55e52422ad829a59df350b7ea58c5f4f46669ac344f201da06af00a4201450` |
| LK slice | `0xf1000` |
| Base | `0xf4800000` |
| End | `0xf6000000` |
| BSS | `0xf4c3c000 .. 0xf5079908` |

The BSS range is byte-identical to the A35 (`A356EXXSBDZH1`) probe, which is a
useful cross-model coincidence; it is still derived from the descriptor at
`0xf1030`, not hardcoded.

Probe output with the two `resolve.py` hunks from issue #8 applied:

```
PASS  parallel_download_init    (0xce800000, 0x7e00000, 0x1e00000)
PASS  compressed_download_init  (0x890010000, 0x8000000, 0x2000000)
FAIL  compressed output block   RuntimeError: compressed output: []
FAIL  Odin setter/reply         RuntimeError: Odin setter: []
FAIL  screen printf/cursor      IndexError: list index out of range
PASS  blk_bread                 0xf48472f8   (vtable slot 0xa8)
PASS  blk_bwrite                0xf48474f4   (vtable slot 0xb0)
FAIL  em_crypto_sha256          RuntimeError: SHA-256 XREF not found
FAIL  blk shift                 RuntimeError: block shift
```

**5 PASS / 4 FAIL**, i.e. one more than the X510/A26 reports, because the block
wrappers resolve here too.

---

## The four failing rows, resolved manually on M356B

These are the rows the probe repo lists as remaining work. Their heuristics fail
on shape, not because the code is absent.

### `compressed output block`

* Output base `0x89a010000` is a literal pair at file `0x1aef98`:
  `movz x8,#0x9a01; movk x8,#8,lsl#32`, used at `0x1aefa4`
  (`add x0,x8,x22`).
* Input copy base `0x898010000` at file `0x1aef54`.
* Block size `0x100000` at `0x1afff8`/`0x1af02c`; stored-block flag
  `0x80000000` handled at `0x1aefdc`-`0x1af050`.
* The cursor `x22` is reset per job (`0x1aef78`), and the carried field
  `[ctx+0x3c]` is capped at `0x1e00000` (30 MB).

So the row resolves, but the accumulator is **not** host-relocatable on this
build. See `PORT_NOTES_s5e8835.md` §4.1.

### `Odin setter/reply`

The heuristic looks for an Odin callback setter. There isn't one:

* session object at file `0x7e3a0e` (runtime `0xf4ef2a0e`);
* `+0x38` = `malloc(0x2000)` PIT buffer, `+0x40` = `malloc(8)` reply buffer,
  `+0x48` = device-chosen RX/flash destination;
* replies are written by `FUN_001ac0f8` (file `0x1ac0f8`) straight into
  `*(session+0x40)` and sent by a **direct call** to the TX primitive at file
  `0x1008bc` (runtime `0xf480f8bc`).

No `blr` through a global anywhere in the reply path — the same conclusion
riccardomarino reached on s5e8845.

### `screen printf/cursor`

Present but PAC-built (the probe repo's PAC explanation applies). The display
hooks called indirectly in the download path are at runtime
`0xf4c9bab8`, `0xf4c9bac0`, `0xf4c9bac8` (see `PORT_NOTES` §5). Compiling the
three screen macros to no-ops is the practical resolution, as the probe repo
suggests.

### `em_crypto_sha256`

Heuristic fails, but the primitive is locatable:

* SHA-256 round-constant table at file `0x1b5ac0` (runtime `0xf48c4ac0`);
* referenced with `adr`, not `adrp`: `0x1b4c98`, `0x1b5c4c`, `0x1b5e3c`;
* compression function at file `0x1b4c64` (runtime `0xf48c3c64`);
* the two small wrappers around the table are at `0x1b5c40` and `0x1b5e30`.

The compression function is reached indirectly (no `bl` callers), so the one-shot
`(data, len, out)` wrapper still needs to be identified from the crypto
descriptor table.

### `blk shift`

`BLK_SHIFT = 12`. Our PIT confirms the unit directly: `UP_PARAM` is 2048 blocks
× 4096 = 8 MiB, and `BOOTLOADER`/`sboot.bin` is consistent at 4096 B. The probe
repo derives the same value from `BOOTLOADER_A = 1645 blocks`.

---

## What this adds to the family picture

| | M356B (this) | A35 | A26 | X510 | A54 |
|---|---|---|---|---|---|
| LK slice | `0xf1000` | `0xf1000` | `0xf1000` | `0xf1000` | `0xf1000` |
| Base | `0xf4800000` | `0xf4800000` | `0xf4800000` | `0xf4800000` | `0xf4800000` |
| BSS start | `0xf4c3c000` | `0xf4c3c000` | `0xf4c3c000` | `0xf4c3d000` | `0xf4c44000` |
| BSS end | `0xf5079908` | `0xf5079908` | `0xf5105df8` | `0xf507a908` | `0xf5087270` |
| PAR/IN | match | match | match | match | match |
| Structural rows | 5/9 | 4/9 | 4/9 | 4/9 | n/a |

Two different model lines (M and A) landing on the same BSS range is another
sign that the LK is a shared codebase across this SoC generation.

The negative result stands: resolving every row does not produce a write
primitive. The reply object has no callback, and the decompression accumulator is
a fixed literal. A loader layout can be derived for M356B from this table, but
the KEY2 chain still lacks its first step.
