# M356B / s5e8835 — Secure Boot KEY2 research

Static and hardware-verified research notes on the Samsung Galaxy M35 5G
(SM-M356B, Exynos 1380 / `s5e8835`), focused on the Secure Boot **KEY2**
fusing path reachable from Download Mode.

> **Status: research notes. OUTCOME: the one real fuse run hard-bricked the
> test device** (no power, no USB, no Download Mode). See
> `docs/M35_FUSE_ATTEMPT_1.md` §7. The KEY2 fuse is **irreversible**; do not
> run any fusing step on hardware you do not own or cannot afford to lose.
> Read `docs/KEY2_FUSE_STEP_BY_STEP.md` before repeating this on any device.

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
* an offline fresh-key pipeline — key generation, candidate re-signing, and an
  independent verifier (`tools/generate_fresh_keys.py`,
  `tools/resign_bundle.py`, `tools/verify_candidate_bundle.py`),
* the fused-flash host driver that ties the fresh-key images to the combined
  fuse+flash payload in one session (`tools/fuse_flash.py`,
  `tools/payloads/payload_fuseflash.S`) — gated behind `--irreversible`,
* a KEY2 fusing payload generator that reads the operator's **own** key
  (`tools/make_fuse_payload.py`) — no key material is published here,
* an executable model of the transport and synthetic tests for the payload
  generators and flash table (`tools/test_*.py`),
* a reusable step-by-step procedure and retrospective for repeating this on
  another device (`docs/KEY2_FUSE_STEP_BY_STEP.md`).

## Running the tests

```sh
python3 -m pytest tools/ -q        # canonical: 93 tests (pytest also runs the unittest suites)
# or, unittest only (excludes the pytest-style test_fresh_pipeline.py):
python3 -m unittest discover -s tools -p 'test_*.py'
```

## Verified results (summary)

*Capabilities below up to `abort semantics` are hardware-verified on the
author's device or reconstructed from firmware disassembly/emulation
(`model_odin_state.py`); the KEY2 fuse was executed exactly once and the
device did not survive it.*

| capability | result | basis |
|---|---|---|
| EL1 code execution, MMU off | payload runs at `0xe0001000`; `CurrentEL = 1` | hardware-verified |
| block I/O | `blk_bread` / `blk_bwrite` byte-exact | hardware-verified |
| partition ABI | `sector = PIT.start × 8`, `count` in bytes, LUN from PIT | hardware-verified |
| multi-image flashing | table-driven, two images verified 0-diff | hardware-verified |
| download framing | LZ4 blocks, bit 31 = stored, 1 MiB per-block cap | static + emulated |
| decoder bounds | `dst + capacity`, wild-copy margins 8 / 0x1a / 0xc | static + emulated |
| abort semantics | error path queues a marker and spins (no flush) | static + hardware-observed |
| fuse payload | executed with invalid table (`0x1ff/1`) and for real once | hardware-verified |
| real fuse + re-signed flash | device never re-enumerated; hard brick | hardware-observed |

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
python3 tools/make_fuse_payload.py --key /path/to/hmac.bin --out payload_fuse.S
```

This reads the local 32-byte keyset, prints only its CRC32 (never the key
bytes), and writes `payload_fuse.S` with `0600` permissions.

## Safety and scope

* No key material, no vendor firmware, no signed images are included.
* The fusing step is irreversible and is gated behind an explicit
  `--irreversible` flag in the client.
* Fusing and flashing a matching bootloader must happen in the same session
  (validate bundle → fuse KEY2 → flash re-signed BL on fuse success); either
  step without the other leaves the device without Download Mode. See
  `docs/KEY2_FUSE_ANALYSIS.md` (§19.4).

## References

* Gabriel2392 / `dlexec` and related Exynos download-mode research
* SVE-2026-3546 / CVE-2026-21155 (public advisory)
* Samsung `sboot`/LK download protocol, reconstructed in `docs/`

## License

MIT — see `LICENSE`.
