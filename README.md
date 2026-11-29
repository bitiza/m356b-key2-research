# M356B / s5e8835 — Secure Boot KEY2 research

Static and hardware-verified research notes on the Samsung Galaxy M35 5G
(SM-M356B, Exynos 1380 / `s5e8835`), focused on the Secure Boot **KEY2**
fusing path reachable from Download Mode.

> **Status: research notes.** The device used for this work was the author's
> own. The KEY2 fuse is **irreversible**; do not run any fusing step on
> hardware you do not own or cannot afford to lose.

## Device / firmware

| item | value |
|---|---|
| model | SM-M356B (Galaxy M35 5G) |
| SoC | Exynos 1380 (`s5e8835`) |
| bootloader | `M356BXXU8DZE3` (Android 16) |
| exploit reference | `Gabriel2392/dlexec` chain shape; SVE-2026-3546 / CVE-2026-21155 |

## What this repository contains

* a reproducible Download Mode client for the device (`tools/m35_exec.py`),
* the full LK download-protocol reconstruction: command packets, session
  state, the LZ4/stored-block frame format, the decoder contract and the
  worker's abort semantics (`docs/M35_*`),
* a KEY2 fusing payload generator that reads the operator's **own** key
  (`tools/make_fuse_payload.py`) — no key material is published here,
* an executable model of the transport with 29 regression tests
  (`tools/model_odin_state.py`, `tools/test_model_odin_state.py`).

## Verified results (summary)

| capability | result |
|---|---|
| EL1 code execution, MMU off | payload runs at `0xe0001000`; `CurrentEL = 1` |
| block I/O | `blk_bread` / `blk_bwrite` byte-exact |
| partition ABI | `sector = PIT.start × 8`, `count` in bytes, LUN from PIT |
| multi-image flashing | table-driven, two images verified 0-diff |
| download framing | LZ4 blocks, bit 31 = stored, 1 MiB per-block cap |
| decoder bounds | `dst + capacity`, wild-copy margins 8 / 0x1a / 0xc |
| abort semantics | error path queues a marker and spins (no flush) |
| fuse payload | generated locally, gated behind an explicit flag |

## Layout

```
docs/      analysis write-ups and hardware test records
tools/     client, models, tests, generators
tools/payloads/*.S   experiment payload sources (AArch64)
testdata/  small synthetic test vectors
```

## Building the payloads

```sh
aarch64-linux-gnu-as tools/payloads/payload_multiflash.S -o /tmp/x.o
aarch64-linux-gnu-objcopy -O binary /tmp/x.o /tmp/x.bin
```

The KEY2 payload is **not** in this repository. Generate it from your own key:

```sh
python3 tools/make_fuse_payload.py     # reads a local keyset, writes payload_fuse.S
```

## Safety and scope

* No key material, no vendor firmware, no signed images are included.
* The fusing step is irreversible and is gated behind an explicit
  `--irreversible` flag in the client.
* Fusing before flashing a matching bootloader leaves the device without
  Download Mode; the order matters and is documented in
  `docs/KEY2_FUSE_ANALYSIS.md`.

## References

* Gabriel2392 / `dlexec` and related Exynos download-mode research
* SVE-2026-3546 / CVE-2026-21155 (public advisory)
* Samsung `sboot`/LK download protocol, reconstructed in `docs/`

## License

MIT — see `LICENSE`.
