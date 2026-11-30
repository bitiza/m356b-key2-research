# KEY2 fuse — mechanism and M35 port plan

Status: **mechanism understood; M35 layout/loader port in progress.** No fuse
has been attempted. The device is unfused (`warranty_bit=0`, `verifiedbootstate=green`).

Reference: `refs-gabriel` (SVE-2026-3546 PoC, s5e8825/s5e9925). Its README lists
**s5e8835 as fusible with the same SVE**.

---

## 1. The OTP primitive (confirmed from the M35 LK)

M35 LK calls the secure monitor with SMC function ID **`0xC2001014`** (built at
`mov w0,#0x1014; movk w0,#0xc200,lsl#16`; sites at file `0x109e34`, `0x10a32c`,
`0x10a3dc`, `0x10a490`, `0x10a554`, … runtime `0xf4818e34`+).

Arguments: `x0 = 0xC2001014`, `x1 = selector`, `x2 = argument`, `x3 = 0`.

Fuse selectors from the reference payload:

| selector | meaning |
|---|---|
| `0x16` | OTP_WRITE_KEY2 — program the 32-byte KEY2 |
| `0x17` | OTP_USE_KEY2 — enable use of the fused key |

LK itself uses selectors `1..0x15` and `0x100..0x113`; the highest it uses is
`0x15`, so `0x16/0x17` are the next OTP operations and are not gated by any LK
code path we need (the payload calls the SMC directly, bypassing the
`CM_OTP_SW_BLOCK` in LK).

### KEY2 data structure (192 bytes, 64-byte aligned)

```c
struct otp_data {
    u8  key[128];     // low 32 bytes = KEY2, rest zero
    u32 key_len;      // 32
    u32 checksum;     // zlib.crc32(key[0:32])
    u64 reserved[3];  // zero
};
```

**The checksum is plain `zlib.crc32` of the 32-byte key** — verified:
`crc32(43c88ab6…b612) = 0x8C53BDC3`, which is exactly the constant in the
reference payload. It is derived, not SoC-specific.

### What KEY2 is

KEY2 is a 32-byte **HMAC key**, not a hash of a public key. The ST1 CodeSigner
footer authenticates the ST1 public key with

```
HMAC-SHA512(KEY2, st1_pub_blob[0:136])[0:32]
```

(`signer/cs.py: sign_st1`). So fusing KEY2 tells the boot ROM to trust the ST1
public key whose blob is in `fld.bin` (the key image), and the rest of the chain
(ST2 tee/ree keys, AVB key) hangs off that.

Consequence: **the re-signed BL must be in flash before the fuse takes effect on
the next boot.** Fuse without flashing → the device will not boot. Flash without
fusing → the current Samsung KEY2 rejects our ST1 key. Both must happen in the
same loader run, flash first, then fuse, then reset.

---

## 2. Reference pipeline

1. `sign_bl.py --soc SOC BL.tar.md5 device.pit`
   - replaces the AVB keys in `keystorage.bin`/`harx` and provisions our ST2 ree
     pub blob in `fld.bin`;
   - re-signs `fld.bin` ST1 (our st1 key), the BL parts and whole images ST2,
     the PIT ST2, and vbmeta ST2;
   - patches LK: D2/download-mode bypass (`patches.py`) + tag rename.
2. `resolve.py --soc SOC BL_RESIGNED.tar.md5` → LK offsets/features.
3. `build_loader.sh` → `loader.bin` + `loader/bundle.bin` (LZMA bundle of images).
4. `flash_and_fuse.py --soc SOC` → stages the loader through the download
   protocol, runs it, the loader flashes the bundle via `blk_bwrite`, writes
   `otp_data`, SMCs `0x16` then `0x17`, resets.

## 3. M35 port status

Geometry that already resolves on the M35 LK (`sboot.bin[0xf1000:]`, base
`0xf4800000`):

| item | value |
|---|---|
| image_map | base `0xf4800000`, end `0xf6000000`, BSS `0xf4c3c000..0xf5079908` |
| V3 input | base `0x890010000`, total `0x8000000`, slot `0x2000000` |
| parallel | base `0xce800000` |
| V3 map attrs | `0x705` → **executable** (XN=0), so `code_area="download"` works |
| control_fns | restore `0xf49370e0`, mmu-off `0xf481d484`, mmu-on `0xf481d42c` |
| blk_bread | `0xf48472f8` (vtable +0xa8) |
| blk_bwrite | `0xf48474f4` (vtable +0xb0) |
| block shift | `12` (4 KiB) — `io_shift` heuristic fails, hardcode |
| compressed output base | `0xc5000000` (dlexec `outBase`) |

Resolvers that still need M35-specific work: `comp_output`, `send_info`,
`sha256_fn`, `screen_fns`, `l2_table` (l2 not needed for the download code area).

### Simplification available

The V3 staging area is executable, so the loader can run there with the MMU on
— no PTE remap/stage trampoline is needed. Our proven dlexec chain can eret to
`CODE_ADDR` directly, so we may not need the reference's fn-ptr `invoke` path or
its `send_info` resolution either.

## 4. Remaining unknowns (must be resolved before any fuse)

1. M35 `sboot.bin` part boundaries (for `s5e8835.json`). One CodeSigner info
   exists at file `0x5d1020`, image name `sboot.bin`, payload end `0x5d1330` —
   so the M35 BL appears to be a **single ST2 image**, not per-part signed like
   s5e8825.
2. The `fld.bin` key block layout for the M35 (ST1 footer offsets, AVB key
   slots) — required for `sign_bl`.
3. Confirm selector `0x16`/`0x17` on this exact EL3/TZ build. The SMC router is
   `harx.bin` (`smc_fid[…]`, plug-in framework) and the Samsung SMC/OTP plug-in
   is in `tzar.img` (compressed TEE archive, `key2` strings). Safe empirical
   probe: call a read-only selector (`0x112` ENABLE_ANTIRBK read / `0x113`
   MODEL_ID read) from our EL1 payload and check the return/registers.
4. The loader's flash target: which PIT entries/LUNs the bundle images map to.

## 5. Safety gate

Nothing in this file is a fuse instruction to run yet. The fuse step is
irreversible and stays blocked until (a) the re-signed BL is verified flashable,
(b) the SMC selectors are confirmed, and (c) the user explicitly approves.

---

## 6. M35 signing structure (measured)

Every BL image carries the same identity:
`firmware M356BXXU8DZE3`, `product SM-M356B_SWA_INS_EKEY0`,
`keyset SRPXA30A008`.

All signed images are CodeSigner v5 **ST2, kind=1 (ree), image type 4**, with
the same stock key index `0x1e2cb528` — unlike s5e8825 there is no tee/ree
split. `dtp.bin` and `ssp.img` carry no CodeSigner metadata.

| image | boundary | ST2 footer | note |
|---|---|---|---|
| `fld.bin` | `0x4330` | `0x4120` | key block; bl1 = `0x0..0x4000` (u32[0]=32), ST1 footer at `0x36c8`, type 5 |
| `harx.bin` | `0x200310` | `0x200100` | signed part `0x0..0x200000` + tail |
| `keystorage.bin` | `0x4310` | `0x4100` | signed part `0x0..0x4000` + tail |
| `ldfw.img` | `0x138310` | `0x138100` | signed part `0x0..0x138000` + tail |
| `sboot.bin` | `0x5d1330` | `0x5d1120` | signed part `0x0..0x5d1330`; vbmeta at `0x5d2000` |
| `tzar.img` | `0x580310` | `0x580100` | whole image |
| `tzsw.img` | `0x180310` | `0x180100` | signed part `0x0..0x180000` + tail |
| `uh.bin` | `0x47da8` | `0x47b98` | whole image |
| `up_param.bin` | `0x2ebb10` | `0x2eb900` | unsigned in practice |
| `vbmeta.img` | `0x2790` | `0x2580` | AVB top-level |

`sboot.bin` component map (from the density scan):

| range | content |
|---|---|
| `0x000000..0x09f000` | EPBL + BL2 |
| `0x0e0000` | small data table |
| `0x0ed000..0x2e0000` | LK (DTB at `0xed000`, code at `0xf1000`) |
| `0x310000` | small table |
| `0x4f0000..0x510000` | component (~98 KB) |
| `0x550000..0x5a0000` | component (~260 KB) |
| `0x5d1020..0x5d1330` | CodeSigner info + ST2 footer |

The D2 patch (`patches.py`) does not match this LK yet ("D2 layout"). It is a
UX/download-screen patch and can be skipped for the fuse path.

### Layout consequence

`s5e8835.json` can mirror `s5e8825.json`:
`fld.bin` = parts `bl1 0x0..0x4000` (st1) + tail, image st2/ree, avb `fld`;
`sboot.bin` = extraction parts (`head`/`lk`/`tail`, stage null) + image st2/ree,
avb `bootloader`; the other images per their measured signed-part boundary.
`layout.lk()` needs the LK sub-slice `0xf1000 .. 0x2e0000`.

---

## 7. Host-side re-signing validated (no device involvement)

`s5e8835.json` now exists in `refs-gabriel/`, and `layout.py` lists `s5e8835`.
Measured part boundaries that verify against the stock keys:

| image | parts |
|---|---|
| `fld.bin` | `bl1 0x0..0x4000` (st1), tail |
| `harx.bin` | `harx 0x0..0x200000` (st2 ree), tail |
| `keystorage.bin` | `keystorage 0x0..0x4000` (st2 tee, avb_keys), tail |
| `ldfw.img` | `ldfw 0x0..0x138000` (st2 tee), tail |
| `sboot.bin` | `epbl 0..0x13000` (tee, header), `bl2 0x13000..0x97000` (ree), `pad 0x97000..0xed000`, `dpm 0xed000..0xef000` (tee), `pad2 0xef000..0xf1000`, `lk 0xf1000..0x4f1000` (ree), `el3 0x4f1000..0x551000` (tee), tail |
| `tzar.img` | whole st2 ree |
| `tzsw.img` | `tzsw 0x0..0x180000` (st2 tee), tail |
| `uh.bin` | whole st2 ree |
| `vbmeta.img` | st2 ree |

- `load_stock(BL_DZE3, "s5e8835")` → `check ok`, firmware `M356BXXU8DZE3`.
- `sign_images(...)` with the repo keyset → `check ok`.
- Round-trip tar: `work/port/BL_M356BXXU8DZE3_RESIGNED_testkeys.tar.md5`
  (md5 `7e023c728f90e2908bfd210327edf4eb`), reloads and verifies.

One port fix was needed: `cs.provision_fw_key` rejected the M35 keystorage
because the seven AVB partitions legitimately share one key index
(`0x3f9f075f`). The check now enforces index uniqueness only for the P-384
key entries.

**These test signatures use the public keys in `refs-gabriel/signer/keys`.**
Before any real fuse, a fresh keyset must be generated so the fused KEY2 is
private to this device.

Still open: PIT dump/sign, loader build + invoke, and the fuse itself.

---

## 8. OTP service probes on hardware (read-only)

| probe | call | result |
|---|---|---|
| direct SMC, MMU off, EL1h | `SMC(0xC2001014,0x113,0,0)` | `x0=0x1000, x2=1` — rejected |
| direct SMC, SPSR EL3h | same | no change; `smc` is illegal at EL3, so this faulted |
| LK wrapper `FUN_0x10b3b0`, MMU on | same | output stayed `0xdeadbeef` — wrapper failed |

Cause: LK enables **OTP_SW_BLOCK** during boot hardening. `FUN_0x109e14`
(`otp_sw_block_enable`) does `SMC(0xC2001014, 0x1003, 0, 0)` and logs
`[OTP] OTP_SW_BLOCK enable start/success`; the caller at `0xf4824050` runs it
right after `RPMB: key blocking: success` / `RPMB: hmac blocking: success`.

So selector `0x113` (and the other read selectors) are blocked at runtime.
This matches dlexec's README note that the payload "bypasses the
CM_OTP_SW_BLOCK". The reference's fuse payload calls `0x16/0x17` directly and
is reported working on s5e8825/s5e9925, so the KEY2 selectors are presumably
not covered by this block — but that is **not yet proven on s5e8835**.

### Proposed non-destructive validation

Call `0x16` with a deliberately invalid `otp_data` (`key_len=0`, `checksum=0`,
zero key) and observe the status:

* `0x1000` (blocked) → the block covers the fuse too; need an unlock path.
* a validation error (length/CRC/auth) → fuse selector is live and validates
  before programming; a real fuse call would then be meaningful.

This cannot program a key: the handler must read a 192-byte struct with
`key_len==32` and `checksum==crc32(key)` before it can write OTP. The only
failure mode is a secure-world fault and a reset.

**Waiting for explicit approval before issuing any `0x16` call.**

---

## 9. Loader / flash-path attempts (hardware)

Goal: run a small loader with the MMU on that drives LK `blk_bwrite` to flash a
safe image, then extend it to the re-signed BL.

Findings and bugs fixed along the way:

* `blk_bwrite = 0xf48474f0`, `blk_bread = 0xf48472f4`, block shift 12.
* UH partition: `lun 0`, block `32384`, stock `uh.bin` = `0x47da8` (safe,
  reversible test target). UP_PARAM is too big for one 1 MiB transfer.
* A `mov x0,x8 ; autibsp ; br x4` gadget exists at `0xf480abf8`, so four-argument
  LK calls are possible (`x1..x3` free).
* **memcpy is `0xf485b81c`** (file `0x14c81c`); an off-by-0x1000 error had us
  calling `0xf485c81c`, which faulted. Fixed.
* The V3 slot (`0x890010000`, attrs `0x705`, MAIR index 1 = `0xFF`) is
  **cacheable WB**, so freshly copied code needs a D-cache clean. A
  non-cacheable executable region exists at `0x880010000` (attrs `0x701`,
  MAIR index 0 = `0x44`), which sidesteps that.
* Big-transfer staging carries only 1 MiB per transfer, and the transfer's
  33 MiB raw input lands at `c5000000+counter`, so staged images must live
  above ~`c5210000` (we use `c5300000`/`c5400000`).

Status at pause: with the corrected memcpy and a non-cacheable destination,
a minimal memtest (`"ABCDEFGH"` from `c5300000` to `880010100`) still left the
destination zero. So one of the following remains:

1. the `br x4` gadget path is not being reached (CONTEXT_RESTORE →
   `0xf480abf8`) even though the identical hook1/`mov x0,x8` path works for
   `param_set` via `0xf482711c`;
2. `0x880010100` is mapped read-only in the actual page table;
3. the copied code write is still lost (cache), though the destination is NC.

Next approach: switch to the reference's proven `put_comp` + Odin-callback
staging (`invoke` in `flash_and_fuse.py`), which places the loader via the
download worker and jumps to it through the callback primitive, instead of
memcpy + execute. That requires porting `comp_output`/`send_info` for s5e8835.

No fuse has been attempted; the device is unfused and bootable.

---

## 10. Loader execution solved (MMU-off payload)

The memcpy detour is abandoned.  The reference chain's real trick is the one that
matters: **`CONTEXT_RESTORE` -> `ERET` to `MMU_DISABLE` with `x30 = payload`**.
`mmu_disable` (0xf481d484) clears `SCTLR_ELx.M`/`.C`, `isb`, `ret`s to `x30`, so
the payload starts executing with the MMU off, flat physical addressing, and
every access non-cacheable.  No I-cache/D-cache coherency games are needed.

Context frame layout (from `CONTEXT_RESTORE` disassembly at 0xf49370e0):
`xN` at `8*N`, `sp` at 0xF8 (loaded via x0 then `mov sp,x0`), `elr` 0x100,
`spsr` 0x108.  **`x0` is forced to -1** before `eret`, which is why the gadget
`mov x0,x8 ; br x4` (0xf480abf8) exists as the call primitive.

Working chain (`run_loader` in `work/m35_exec.py`):
* stage payload at `0xE0001000`, ctx at `0xE0000000`, stack at `0xE0100000`
* ctx: `x30 = 0xE0001000`, `sp = 0xE0100000`, `elr = MMU_DISABLE`, `spsr = 0x3c5`
* arm `0xf4c40fa0` <- `CONTEXT_RESTORE`, trigger `cmd(101,9)`

Hardware result (payload_blocktest): marker `0x10ad` appeared at 0xe1000000,
`blk_bread(0xc5600000, 0, 0xfd0000, 0x200)` returned status 0, so staged code
runs at EL1 and LK block I/O is reachable with the MMU off.

## 11. Block I/O ABI (s5e8835)

* `blk_bwrite(buf, lun, offset, count)` @ 0xf48474f0
* `blk_bread (buf, lun, offset, count)` @ 0xf48472f4
* `lun` selects the device through `blk_get_device` @ 0xf4847164, which builds
  the name `"scsi" + digit` for standard LUNs (`"scsi"` string @ 0xf494ac5d).
* **count is in bytes**: LK's own PIT flash callers compute
  `count = blocks << 9` before the call (e.g. @ 0xf49040 / 0xf48c070).
* offset unit is still being pinned down (blocks vs bytes).  LK's param save
  (`param_save` @ 0xf485e244) calls
  `blk_bwrite(buf=0xf4c756b4, lun=0, offset=[0xf4c756a0], count=0x23300)`;
  the live `[0xf4c756a0]` is `0x1b800`.

## 12. PARAM as the only reliable output channel

* DRAM results **do not survive these resets reliably**: two reads of the same
  address differed in individual bits (e.g. 0x0a8454a2 -> 0x0254800a,
  0x...ecae -> 0x...e4ae).  Do not use DRAM as an output mailbox.
* `param_set(item, value, 0, save=1)` @ 0xf485e5e0 persists across the reset
  even when called from the MMU-off payload.
* `PARAM` window: init flag 0xf4c75698, save offset 0xf4c756a0,
  block header 0xf4c756b4 (magic `0xcafe0003`), item array 0xf4c758b4.
* **Items 0x40..0x49 are the kernel command line** (`"console=ram loglevel=7
  ignore_loglevel"`) and are rewritten on every boot.  Do not use them.
  Free scratch items: 0x31..0x3f (0x30 is already holding the 0xdeadbeef test).
* The reset from download mode re-sets PARAM item 4 to `0x641`
  (download-failure flag); `clearflag` clears it and is unrelated to KEY2 work.

**Correction (hardware, section 45).** The claim above that `param_set(...,save=1)`
persists from the MMU-off payload is **wrong**.  In the section-45 probe the
MMU-off payload ran to completion (`blk_bread` returned 0, FNV-32 computed) and
called `param_set(0x30, hash, save=1)`, yet item 0x30 still read `0xdeadbeef`
after reset.  `param_set` with `save=1` only persists when called through the
MMU-on gadget (as section 18 actually recorded for the `0xdeadbeef` marker);
the MMU-off path does not commit the flash save.  Do **not** rely on PARAM as
an MMU-off payload result channel.  The probes instead used the DRAM mailbox at
`0xE0002000`, which was stable across warm resets in this session (section 45).

---

## 13. PIT start/count are in 4096-byte units (not 512)

Verified against the extracted images:

| partition | PIT start | PIT count | count x 4096 | actual image |
|-----------|-----------|-----------|--------------|--------------|
| PIT       | 6         | 2         | 8192 = 0x2000 | device.pit is exactly 0x2000 |
| KEYSTORAGE| 16384     | 128       | 524288 = 0x80000 | keystorage.bin is exactly 0x80000 |
| BOOTLOADER| 10240     | 2048      | 8388608 | sboot.bin is 8388608 |

Corrections for the M35 layout (byte offsets on the LUN):

* PIT        = 6 x 4096      = 0x6000
* BOOTLOADER = 10240 x 4096  = 0x2800000
* PARAM      = 12288 x 4096  = 0x3000000
* UP_PARAM   = 14336 x 4096  = 0x3800000
* KEYSTORAGE = 16384 x 4096  = 0x4000000
* UH         = 32384 x 4096  = 0x7E80000
* BOOT       = 35984 x 4096  = 0x8C80000

The earlier `0xFD0000` / `32384` UH offsets were both wrong.  A read-only probe
(`payload_pitscan.bin`) now scans the first 256 KB for the PIT magic 0x12349876
and checks whether a read at offset 1 matches buffer byte 1 or byte 0x200, which
pins down whether the block layer offset is bytes or 512-byte sectors.

## 14. Why 0xc5000000 / 0xe0000000 cannot host MMU-on code

Two hardware tests failed to run a payload with the MMU on:
* `clean_dcache` -> payload at 0xc5000000 (items 0x37/0x38 stayed 0)
* MMU-off payload -> `MMU_ENABLE` (0xf481d42c) -> continue at 0xe0001100
  (items 0x39/0x3a stayed 0)

Both regions are mapped (CONTEXT_RESTORE reads the frame at 0xe0000000) but are
not executable: LK builds a W^X map, so normal DRAM is XN.  The only executable
region identified so far is the compressed-download input area
`0x890010000..0x898010000` (4 slots x 32 MB), which is exactly what the
reference uses as `CODE_ADDR` (`loader.code_area = "download"`).

Consequence: flash writes must be issued with the MMU on, so either
* call `blk_bwrite` through the `mov x0,x8 ; br x4` gadget (one call per chain,
  but the payload can be staged in advance), or
* patch a PTE and execute from the V3 slot.

---

## 15. Block I/O ABI confirmed on hardware

Read-only probe (`payload_pitscan.bin`) over the first 256 KB:

* PIT magic `0x12349876` found at **device byte 0x6000** -> PIT start field 6
  is in 4096-byte units (matches `payload.c`'s `PIT_SHIFT 12`).
* A read at offset 1 matched buffer byte `0x200` (0 mismatches) and not byte 1
  (9 mismatches) -> the block layer's **offset is in 512-byte sectors**
  (matches `PIT_SHIFT - BLK_SHIFT` = 12 - 9 = 3, i.e. x8).
* count is in bytes (`payload.c` passes `count` directly; LK callers do
  `lsl w3, count_blocks, #9`).

Verified fingerprints (`payload_uhcheck.bin`):

| read | sector | first bytes |
|------|--------|-------------|
| UH    | 0x3F400 | `GREENTEA` (0x45455247 / 0x4145544e) |
| PIT   | 0x30    | `0x12349876` |
| PARAM | 0x18000 | zeros |

Final offset table (sector = PIT start x 8):

| partition  | PIT start | sector | byte |
|------------|-----------|--------|------|
| PIT        | 6         | 0x30   | 0x6000 |
| BOOTLOADER | 10240     | 0x14000| 0x2800000 |
| PARAM      | 12288     | 0x18000| 0x3000000 |
| UP_PARAM   | 14336     | 0x1C000| 0x3800000 |
| KEYSTORAGE | 16384     | 0x20000| 0x4000000 |
| UH         | 32384     | 0x3F400| 0x7E80000 |
| BOOT       | 35984     | 0x46000| 0x8C80000 |

## 16. Flash write proven (`blk_bwrite` through the gadget)

`flash_write` in `work/m35_exec.py` stages an image at `0xc5300000` and runs
`CONTEXT_RESTORE -> ERET -> 0xf480abf8 (mov x0,x8 ; br x4)` with
`x1=lun`, `x2=sector`, `x3=count`, `x4=blk_bwrite`.

Hardware results:

1. stock `uh.bin` (0x47da8 padded to 0x47e00) written to sector 0x3F400:
   no error, partition read back still `GREENTEA` (round-trip identical).
2. 512-byte unique pattern written to **unallocated** sector 0x1000 (between
   MD5HDR at unit 8 and EFS at unit 1024): read back
   `M35-FLASH-WRITE-TEST-...` with 2 single-bit differences.

The two bit differences are in the *reporting mailbox* (DRAM), not the flash:
the same 32-byte window read earlier from 0xe0000000 showed the same kind of
single-bit decay (0x0a8454a2 -> 0x0254800a). A checksum probe
(`payload_vread.bin`) stores the FNV-1a hash three times inside the staging
region to out-vote that noise.

**Consequence for the KEY2 work**: the fuse (SMC 0x16/0x17) can run from the
MMU-off payload (SMC needs no MMU), while flash writes must go through the
MMU-on gadget.  A full port therefore needs both, and the reference's ordering
(fuse first, then flash the newly signed BL) is mandatory: flashing a
non-Samsung-signed BL before the fuse makes the device unbootable.

---

## 17. MMU-on execution: attempts and the PTE route

The reference loader runs in the compressed-download slot with the MMU on.  Two
attempts to reproduce that failed:

1. eret straight to a staged payload at 0xc5000000 (after `clean_dcache`):
   nothing executed (items 0x37/0x38 stayed 0).
2. MMU-off payload -> `MMU_ENABLE` (0xf481d42c) -> continue at 0xe0001100:
   nothing executed (items 0x39/0x3a stayed 0).
3. Staging the payload as the last compressed transfer and entering the V3 slot
   at 0x890010004 via the HOOK2 trigger: nothing executed (item 0x3b).

Regions 0xc5000000 and 0xe0000000 are DMA buffers; LK maps them non-executable
(and likely as Device memory, where instruction fetch is not permitted).

The deterministic route is to patch the page table from the MMU-off payload
(`payload_ptepatch.bin`):

* `MRS TTBR0_EL1`, mask 0x0000FFFFFFFFF000,
* L1 index for 0xe0000000 = 3, follow a table or patch a 1 GB block,
* L2 index = 0x100, patch a 2 MB block (or follow to an L3 page),
* descriptor flags = `0x705` (AF | SH=inner | AttrIndx=1 Normal-WB | block),
  clearing XN/PXN via the address mask,
* `DSB`, `TLBI VMALLE1`, `DSB`, `ISB`, `IC IALLU`, then set `SCTLR_EL1`
  M|C and continue in place.

First attempt used flags 0x405 (SH=01, reserved) and faulted; the payload's
pre-MMU marker 0xbeef was present at 0xe0003000.  The corrected flags 0x705
match the attributes LK itself gives the V3 slot.

## 18. MMU-off flash writes DO work (final answer)

Payload `payload_blswrite.bin` calls `blk_bwrite(0xc5300000, 0, 0x1000, 0x200)`
directly from the MMU-off payload (no gadget) and records `CurrentEL`.

Hardware result:
* marker 0x10ad present, `blk_bwrite` return value 0, `CurrentEL` = **1**
* read-back of sector 0x1000 = `M35-MMUOFF-WRITE-TEST-...` (our pattern)

So a single MMU-off payload can perform an arbitrary number of block writes.
The earlier `param_set` non-persistence was a red herring: PARAM items
0x31..0x3f are reset/defaulted at boot, which is why the values did not show
up (item 0x30's 0xdeadbeef, set through the gadget, survived because that item
is not touched by the boot).

MMU geometry, dumped from the payload for the record:
* `SCTLR_EL1 = 0xc5183a` (M=0, C=0) after `mmu_disable`
* `TTBR0_EL1 = 0xf49ea000`, `TCR_EL1 = 0x11b51c351c` (T0SZ=28, 36-bit VA)
* `MAIR_EL1 = 0xff44` (idx0 = Normal NC, idx1 = Normal WB)
* EL1's L1 table is effectively empty: LK itself runs at EL2/EL3, and the
  dlexec chain deliberately drops to EL1.  That is why enabling the MMU at EL1
  faults, and why the PTE-patch route is a dead end.

Consequence: the whole port can run at EL1 with the MMU off, which is exactly
what `payload_fuse.bin` + a multi-image flash payload need.  No page tables,
no V3 staging, no MMU games.

## 19. M35 KEY2 port - complete recipe (capability verified, fuse not run)

Everything below is executed by ONE payload running at EL1 with the MMU off,
staged at 0xE0001000 and entered via
`CONTEXT_RESTORE -> ERET -> MMU_DISABLE (x30 = payload)`.

### 19.1 Primitives (all hardware-verified)

| primitive | address | notes |
|-----------|---------|-------|
| `blk_bread(buf, lun, sector, bytes)`  | 0xf48472f4 | byte-exact, verified |
| `blk_bwrite(buf, lun, sector, bytes)` | 0xf48474f0 | byte-exact, 0-diff verified |
| OTP SMC | `smc #0` with x0=0xC2001014 | selector in x1 |
| reset | write 0x2 to 0x11863c00 | |

`sector = PIT.block_start * 8` (PIT fields are 4096-byte units, block layer
offset is 512-byte sectors), `bytes` = image length.

### 19.2 Partitions (sector offsets)

PIT 0x30, BOOTLOADER 0x14000, PARAM 0x18000, UP_PARAM 0x1C000,
KEYSTORAGE 0x20000, UH 0x3F400, BOOT 0x46000.

### 19.3 Fuse sequence

```
otp_data at 0xE0002000 (192 bytes, 64-byte aligned):
    key[0..127]   = KEY2 (32 bytes used)
    key_len  @128 = 32
    checksum @132 = crc32(key)
dc civac over the 192 bytes; dsb sy; isb
SMC(0xC2001014, 0x16, &otp_data)   -> fuse KEY2
SMC(0xC2001014, 0x17, 0)           -> take the new key into use
```

Our keyset: `<local keyset>/hmac.bin` = `<KEY2_BYTES_REDACTED>`, CRC32
`<CRC32_REDACTED>`.  `payload_fuse.bin` is generated by `make_fuse_payload.py`.

### 19.4 Mandatory ordering

The reference fuses FIRST and only then writes the newly signed BL.  The same
ordering is mandatory here: writing a BL signed with our key before the fuse
leaves BL1 rejecting LK, which removes download mode and therefore the only way
to fuse.  Fuse and flash must therefore happen in the same session.

### 19.5 Status

* capability complete and tested except the irreversible SMC 0x16/0x17 call,
* the fuse payload is built but has never been executed,
* device remains unfused, Samsung-signed BL in place, PARAM item 4 cleared.

## 20. Staging chunk limit

`write_mem` builds the transfer head as `4-byte stored-block header + data` and
places it in the first 1 MB block of the transfer.  A full 1 MB payload makes
the head 0x100004 bytes, which overflows the block and desynchronises LK (the
next bulk write times out and the device has to be re-entered in download
mode).  The maximum safe chunk is therefore **0xFFFF0 bytes**; the tooling now
uses 0xFF000-byte chunks and rejects larger writes.

No flash write happens when the staging fails - the failure is host-side
during transfer, before the chain is armed.

## 21. Multi-image flash pipeline validated

`multi_flash` stages a descriptor table plus the image bytes, then a payload
walks the table and calls `blk_bwrite` once per chunk.

Hardware result (`payload_multiflash.bin`, 2 entries at sectors 0x1000/0x1008):

* write phase completed: marker `0x1234`, total write status **0**
* host-side read-back (`payload_cmp3.bin`, 512 bytes each vs embedded
  patterns): **0 differing bytes in both sectors**

So a single EL1/MMU-off session can issue multiple block writes correctly.

Two implementation notes:

* the in-payload verify phase crashes after the writes (driver state after
  `blk_bwrite`); verification must be done from the host in a separate
  read-only session (`payload_cmp3.bin` pattern),
* transfer budget: keep to about five `write_mem` transfers per session.  Each
  one currently declares `BIG_BEGIN` (33 MB).  Declaring only 1 MB instead
  breaks placement of the PIT pointer and makes subsequent reads time out, so
  `BIG_BEGIN` must stay.

## 22. Open engineering item before the irreversible run

The full re-signed BL set is ~35 MB, i.e. ~35 one-megabyte chunks, while a
session tolerates only ~5 transfers of 33 MB.  So the bundle cannot be staged
with the current `write_mem` path in one session.

Options, in order of preference:
1. stage the bundle with the raw `put` path (cmd 102/2 + 102/3), which streams
   once into the V3 download area (used by the reference for exactly this),
   then read it from the MMU-off payload - requires confirming that the V3
   physical range (0x890010000) is directly addressable with the MMU off;
2. raise the per-session transfer budget / reuse the download buffer;
3. split the flash into bounded sessions, which is only safe AFTER the fuse if
   the device can still reach download mode (it cannot: the fused key rejects
   the old BL, so this option is not viable on its own).

This must be solved and validated on benign data before any fuse.

## 23. Bulk staging unlocked: the V3 area is directly addressable

Read-only probe (`payload_v3addr.bin`) run at EL1 with the MMU off:

| read | value |
|------|-------|
| word at 0x890010000 | `0x80100000` (stored-block header, 1 MB, stored flag) |
| word at 0x890010004 | 0 |
| own code at 0xe0001000 | `0xd2800009` |
| progress markers | `0x1111`, `0x2222` |

So LK's download area really is at physical **0x890010000** and is readable
with the MMU off.  That removes the ~1 MB-per-transfer staging limit: the whole
bundle can be streamed with the raw `put` path (`cmd 102/2` + data +
`cmd 102/3`), which writes straight into that area, and the payload can then
read it as ordinary memory.

New session shape (`bulk_flash` in `m35_exec.py`):

1. stage context+payload (merged, one transfer) at 0xe0000000,
2. arm `HOOK2 = CONTEXT_RESTORE` and `SESSION_DEST_HI = ctx`,
3. `put(bundle)` - one streaming transfer, any size,
4. trigger with `cmd(101,9)` (no data, so the bundle stays intact).

Bundle format at 0x890010000: `magic 0x4D333542`, `count`, then 16-byte entries
`{sector, size, lun, off}` with `off` relative to the bundle base, followed by
the image bytes.

Transfer budget: four transfers per session, independent of bundle size.

## 24. Raw `put` path does not work on this LK

The reference stages its bundle with cmd 102/2 (announce) + data + cmd 102/3
(complete).  On s5e8835 every variant times out on the first bulk write:

* declare exact size, send exact size -> timeout
* declare padded size (1 MB), send padded -> timeout
* declare size, send padded 1 MB -> timeout

The compressed path (cmd 102/6 + 102/7) is the only transfer primitive that
works on this device, and it carries at most ~1 MB per `write_mem` call while
consuming `BIG_BEGIN` (33 MB) of the 128 MB input area, so a session tolerates
only about five transfers.

## 25. Final status of the port

Verified on hardware:

| item | status |
|------|--------|
| EL1 code execution, MMU off | yes (0x10ad marker, CurrentEL=1) |
| blk_bread / blk_bwrite | yes, byte-exact (0-diff) |
| partition ABI (sector = PIT start x 8, bytes count) | yes, fingerprinted |
| multi-image table-driven flash | yes (2 images, 0 diff) |
| V3 area directly addressable at 0x890010000 | yes |
| fuse payload (SMC 0x16/0x17 + crc32 key) | built, never run |

Open item: staging the ~35 MB re-signed BL bundle in a single session.  Current
transfer primitive allows ~1 MB of payload data per session (plus 4 fixed
transfers), while the raw `put` path does not work here.  Options:

1. port the reference loader properly (build `offsets.py`/`loader_profile.h`
   for s5e8835 - `resolve.py`'s heuristics fail on this LK and need extension);
2. find the correct raw-download protocol variant for this LK by analysing the
   cmd 102/2 handler;
3. reduce the bundle to the minimum set of images that must be re-signed.

Until one of these is solved and validated on benign data, the irreversible
fuse must not be attempted: the device would be left with a fused key and no
way to flash the matching BL.

## 26. M35 address inventory for a loader port

Measured addresses (runtime, LK text is identity-mapped; `runtime = 0xf470f000 +
file_offset`):

| symbol | value |
|--------|-------|
| LK base | 0xf4800000 (`resolve.image_map` reports 0xf47fe000 - a 0x2000 header skew, our formula matches every call made so far) |
| blk_bread | 0xf48472f4 |
| blk_bwrite | 0xf48474f0 |
| param_set | 0xf485e5e0 |
| CONTEXT_RESTORE | 0xf49370e0 |
| MMU_DISABLE | 0xf481d484 |
| MMU_ENABLE | 0xf481d42c |
| clean_dcache | 0xf481cfac |
| call gadget `mov x0,x8 ; br x4` | 0xf480abf8 |
| reset stub | 0xf48023fc |
| Odin TX callback (first) | 0xf4c40fa0 |
| Odin callback (second) | 0xf4c40fa8 |
| session PIT pointer | 0xf4ef2a46 |
| session reply pointer | 0xf4ef2a4e |
| session dest hi | 0xf4ef2a56 |
| download input area | 0x890010000 (128 MB, 4 x 32 MB, executable) |
| decompression output | 0xc5000000 |

Unknown still needed for the reference loader: SHA-256 entry, screen cursor /
printf / display-update entries.  `resolve.py` fails on this LK because its
heuristics expect a `movz+movk lsl 16` pair for the download base, while this
LK builds it as `movz #0x9001,lsl 16` + `movk #8,lsl 32`.

`resolve.py`'s other failures:
* `input_map`: base built with `movk lsl 32` (see above);
* `comp_output`: the instruction pattern around the output base differs;
* `send_info`: the setter is not found by the current pattern (but the two
  adjacent callback pointers 0xf4c40fa0/0xf4c40fa8 are known).

## 27. Multi-block stream staging does not work either

Idea: one `big_transfer` carries a stream of stored blocks
`[u32 len|0x80000000][data]` repeated, so a single 33 MB transfer could stage
~30 MB sequentially.

Hardware result (`stagecheck`, DRAM checksums, no flash writes):

* staged FNV for all three 0x80000 chunks = `0x38091e2d90c22325`, i.e. the
  zero-fill signature (low 32 bits `0x90c22325` = FNV of zeros)
* so the staged region stayed zero: LK's decompressor does not accept multiple
  stored blocks in one transfer, it only honours a single stored block.

Consequences (all measured, not assumed):

| mechanism | result |
|-----------|--------|
| single stored block per `write_mem`, `BIG_BEGIN` declare | works (byte-exact) |
| single stored block per `write_mem`, 1 MB declare | breaks high-offset writes (PIT pointer) |
| multiple stored blocks per transfer | produces nothing |
| raw `put` (cmd 102/2 + 102/3) | times out on first bulk write |
| transfers per session | ~5 with `BIG_BEGIN` |

So the present ceiling is about **1 MB of image data per session**, while the
re-signed BL set is ~37 MB.  Closing this requires understanding LK's
compressed-download framing (the `0x80000000` marker) or its raw transfer
sub-protocol - both are static-analysis tasks in the `cmd 102` handler around
0xf48647ec (init) and the decompressor callbacks it registers.

Everything else in the port is done and hardware-verified; this is the single
remaining blocker before a safe fuse can be attempted.

## 28. Reverse-engineering notes for the download framing (next session)

Goal: find why multiple stored blocks are ignored, or what the raw `put`
protocol really is, so >1 MB can be staged per transfer.

Located so far:

* `compressed_download_init` string at 0xf495385a; its handler builds the
  download descriptor on the stack and calls `0xf48be3dc` (decompressor init):
  * memset 0x890010000, 128 MB (the V3 area),
  * memset 0x89E010000, 0x7E00000,
  * descriptor fields: base 0x8_9001_0000, 0x8000000, 0x2000000, 0x40, 8,
  * callback pointers 0xf4864404, 0xf48644a4, 0xf4864334, 0xf4864370,
    0xf4864224 (get/set output pointer, write/step, error report).
* the callbacks forward to `0xf4885688`, which appears to be the decompressor
  step/write core (it returns negative error codes that callers test with
  `tbz/tbnz #31`).
* `0xf48647ec` has no direct `bl` caller - it is reached through a pointer
  table, so xrefs need a table scan rather than a call scan.

Open questions:
1. Where is the u32 block header parsed and the `0x80000000` "stored" bit
   tested? (Search the pointer-table entries reached from the Odin op-102
   dispatcher, not just direct calls.)
2. Does `cmd 102/6`'s size argument bound the *output* window? (A 1 MB declare
   breaks writes at a 800 MB offset; 33 MB works.)
3. What does `cmd 102/2` expect - the exact-size, padded-size and
   declare-then-padded variants all time out.

Tools: `capstone` scripts used throughout this session (adrp/add xref scanner,
`callers()` for `bl` targets, qword scanner for pointer tables).

## 29. Found the download -> flash loop

`compressed_download_init` starts at **0xf4864734** (its only caller is at
**0xf4863090**).  That caller is the per-chunk loop:

```
0xf4863030..0xf4863064  parse PIT entry bytes, blk_bwrite(...)   ; flash one chunk
0xf4863068              mov w0, #0x94; bl log
0xf4863074              ldr w8,[0xf4c9b44c]; cmp w8,#4            ; transfer mode
0xf4863084/8c           bl 0xf4807ca8; bl 0xf48217c8; bl 0xf48644e8
0xf4863090              bl 0xf4864734   ; re-init the decompressor
```

So LK's download is intrinsically **one chunk per transfer**: receive, write to
flash, re-initialise.  That explains every staging failure above:

* a transfer carries one chunk (bounded by the transfer block size),
* multiple stored blocks in one stream are ignored (the stream is consumed as a
  single chunk),
* declaring 1 MB changes the chunk window and breaks the high-offset PIT write.

The practical lever is therefore the **transfer block size** (`cmd 100/5`), not
the declare size.  `BIG_BLOCK = 0x400000` is being tested
(`stagebig test4m.bin`): one 4 MB stored block in a single transfer, checksummed
in DRAM.  If that passes, the per-session ceiling becomes ~4 MB x transfers.

## 30. 4 MB transfer block: link accepts it, the following walk does not

`stagebig test4m.bin` with `BIG_BLOCK = 0x400000`:

* the 0x3FF000-byte payload was staged in a single transfer **without error**
  (so a 4 MB block is accepted over USB and by LK),
* the immediately following `write_mem(ctx)` timed out inside `walk()`
  (`put_block` -> `cmd(102,7)` reply never came).

So the transfer size itself is not the wall; the walk that follows a large
block is.  Likely cause: `cmd(100,5,..)` block-size state after a 4 MB block is
not what the 1 MB/8-byte walk steps assume.

Next ideas, in order:
1. place the context/payload *before* the big data transfer by choosing
   addresses so no walk follows the big block (e.g. big block staged last at an
   address above REPLY_PTR), or
2. re-issue `cmd(100,5,(0x100000))` / `(8)` explicitly right before the walk and
   add a `cmd(102,0)` reset, or
3. verify the block-size state by sending a second 4 MB block immediately
   (if that works, only the walk transition is broken).

## 31. 4 MB block route closed (two independent blockers)

1. `stagebig` (4 MB block at 0xc5300000, then context write): the data transfer
   succeeds, the following 429 MB walk times out in `put_block`.
2. `stagehigh` (4 MB block last at 0xf5000000, trigger via HOOK2): all transfers
   succeed, but the payload never runs - the HOOK2 trigger does not fire in this
   configuration (minimal `hook2test` payload also absent; 0xe0000000 stayed 0).

`payload_addrchk.bin` separately proved 0xf5000000 **is** valid DRAM
(read completed, both markers present), so the address was not the issue.

Conclusion: with the transfer block at 1 MB (proven, byte-exact) the session
ceiling stays ~1 MB of image data.  Raising it needs either a working walk
after a large block or a working data-free trigger - both currently fail.

Current best path for the real thing remains the reference loader port
(§26/§28): build `offsets.py`/`loader_profile.h` for s5e8835 and stage the
bundle through LK's own per-chunk download loop, which is what the loop at
0xf4863090 implements.

## 32. Odin cmd-102 protocol state machine (static reconstruction)

### 32.1 Command packet

Commands are accumulated into a 0x400-byte buffer (0xf4863c6c: `cmp w8,#0x400`;
on reaching 0x400 it memcpys the packet to the stack).  The first two u32 are:

* `[0]` op   -> stored at **0xf4c9bf14**
* `[1]` sub  -> stored at **0xf4c9bf18**

Dispatch reads the op at 0xf4863ae0 (`cmp w9,#0x65` = 101, `cmp w9,#0x66` = 102).

### 32.2 Session state block

Base **0xf4c9bed8**, cleared on completion by
`memset(0xf4c9bee8, 0, 0x38)` at 0xf4863dbc:

| offset | address | meaning |
|--------|---------|---------|
| +0x00 | 0xf4c9bed8 | declared total size (x2 of the init) |
| +0x08 | 0xf4c9bee0 | received byte offset (advanced by each USB chunk) |
| +0x10 | 0xf4c9bee8 | total, rounded up to a multiple of the packet size |
| +0x18 | 0xf4c9bef0 | state flag |
| +0x28/+0x30 | 0xf4c9bf00 | two pointers handed to the init |
| +0x3c | 0xf4c9bf14 | op |
| +0x40 | 0xf4c9bf18 | sub |
| +0x44 | 0xf4c9bf1c | busy/flag |
| +0x48 | 0xf4c9bf20 | current USB transfer pointer |
| +0x50 | 0xf4c9bf28 | current USB transfer length |

### 32.3 State initialiser (cmd 102/6)

0xf4863a20, called with x2 = declared size:

```
pkt = [0xf49e52d0]                  ; "packet data size" (cmd 100/5)
state.total   = size
state.offset  = 0
rounded       = ceil(size / pkt) * pkt
chunk         = min(pkt, size)
state.rounded = rounded
state.flag    = 1
state.cur_ptr = ptr ; state.cur_len = chunk
```

If `chunk >= 16 MB` (`lsr x12,x8,#0x18; cbnz`) a special path skips the 6-byte
header write.

### 32.4 Receive worker

0xf4863a88 (x0 = buffer, w1 = length):

```
if !busy: copy-header path
off = state.offset + len
state.offset = off
if op == 101:        -> completion path
if op == 102:
    sub' = sub & ~4
    if sub' != 2:    -> error
    if off >= state.rounded: -> completion (0xf4863dbc)
    else:            -> stream to the decompressor (0xf4863d88)
```

Completion (0xf4863dbc) sends a final 6-byte header and clears the state.

### 32.5 cmd 100/5 = "packet data size"

At **0xf48bc7ec** the 64-bit value built from the packet is stored to
0xf49e52d0, right after the log string
`"packet data size is changed to %ld."` (0xf495e7ec).
This is the *only* writer of that global, and it is the maximum USB chunk.

### 32.6 cmd 102/7 = per-chunk completion loop

0xf4863090: parse PIT entry, `blk_bwrite`, log, transfer-mode check, then call
0xf4864734 (`compressed_download_init`) again - i.e. **one decompressor session
per chunk**.

### 32.7 Which constraint produced each observed limit

* **Session state / worker, not framing:** each 102/6..102/7 pair is one
  decompressor session; the state is cleared at completion.  A single stream
  carrying several stored blocks is consumed as *one* session, so only the
  first block is honoured - this is why the multi-block stream produced nothing
  (the trailing blocks are never entered as new sessions).
* **Buffer/seek semantics:** the walk works by declaring a large stored block
  while sending only 8 bytes; the buffer behind it is zero-filled, so the
  decompressor emits zeros and advances the output pointer.  That works only
  while the declared output stays inside the session's rounded total.
* **Session state, not size:** a 1 MB "packet data size" makes the init round
  the total to 1 MB, so a subsequent write targeted at a ~800 MB offset (the
  PIT pointer) is outside the session's accounted range - exactly the read
  breakage observed.
* **Worker:** a 4 MB packet size is accepted (the 0x3FF000 transfer completed),
  but the *following* walk declares 1 MB stored blocks while the worker now
  chunks/rounds at 4 MB, so the accounting diverges and the transfer stalls.

### 32.8 Correction / confidence levels

The state-machine reconstruction above is direct disassembly evidence.  The
*explanations* of each limit need different confidence labels:

| claim | confidence | basis |
|-------|-----------|-------|
| command = 0x400-byte packet, op at +0, sub at +4, stored at 0xf4c9bf14/18 | high | 0xf4863c6c..0xf4863cb8 |
| state block at 0xf4c9bed8, cleared 0x38 bytes at completion | high | 0xf4863a20, 0xf4863dbc |
| cmd 100/5 sets `[0xf49e52d0]` = "packet data size" | high | 0xf48bc7ec + string 0xf495e7ec |
| one decompressor session per 102/6..102/7, re-init in the per-chunk loop | high | 0xf4863090 -> 0xf4864734 |
| multi-block stream only honours the first block | medium | observed zero staging; consistent with one session per transfer |
| 1 MB packet size breaks high-offset writes | **low** | the two "confirmations" were separated by power cycles; a device-state explanation cannot be excluded |
| 4 MB packet size breaks the following walk | medium | transfer completed, next `put_block` reply timed out; could be the 8-byte vs 4 MB session accounting |

`model_odin_state.py` reproduces the chunk plan and rounding, but shows that
`put_block` declares an **8-byte session** while driving a 1 MB decompressed
output, so the decompressor output is *not* bounded by the session total.
That rules out the simplest "output bounded by rounded total" explanation and
means the packet-size/read interaction is still open.

What is established beyond doubt:

* the worker chunks at `[0xf49e52d0]` and tracks `offset` against a rounded
  total (session state),
* each 102/6..102/7 is one decompressor session, and the per-chunk loop
  re-initialises it (worker),
* the 128 MB input area is memset per init (buffers are generous, not binding),
* the stored-block `0x80000000` header drives the decompressed output (framing).

---

## 33. V3 decompression identified: LZ4 block frames (supersedes §32.7)

Static analysis only (no device interaction).  Full write-ups:
`M35_DECOMPRESSOR_IDENTIFICATION.md` and `M35_V3_DECOMPRESSION_CALLGRAPH.md`.
Model + tests: `model_odin_state.py`, `test_model_odin_state.py`.

### 33.1 The contract

```
Frame  := Block*
Block  := u32le hdr, payload
hdr    := (1<<31 | n)  stored block, n raw bytes
        | n            LZ4 block, n compressed bytes
n      <= 0x100000      hard check at 0xf48bdfe0
input  : decode copy at 0x8_9801_0000
output : 0x8_9A01_0000
budget : blocks = max(1, round_up(request_len,1MiB) >> 20)  (0xf48bdf68)
LZ4    : 0xf493511c (thunk 0xf4935478) x0=src x1=dst w2=capacity
         returns consumed *input* bytes, -1 on error
```

The header length is the **input-side** payload size.  The decompressed size is
implicit in the LZ4 stream; the decoder's return value is compared against the
header length (`cmp w0,w25` at 0xf48be054), not against an output size.

### 33.2 Corrected attributions

| earlier claim | correction |
|---|---|
| `0xf4885688` is the decompressor | it is the partition-write/error path (`"Write %s Partition"`, `pit_flash_binary`) |
| codec is LZMA/zlib/custom | LZ4 block decode (`0xf493511c`) |
| `0x80000000` is an opaque marker | it is the stored/compressed flag (bit 31) |
| output bounded by session total | output capacity is passed per block (1 MB or page remainder) |

### 33.3 Confidence labels after §33

| claim | confidence |
|---|---|
| command packet, op/sub, dispatch | high |
| session block layout / completion memset | high |
| cmd 100/5 sets the packet data size | high |
| context init at 0xf48be3dc, 4 slots, 2 rings, mallocs | high |
| LZ4 at 0xf493511c with the stated contract | high |
| 1 MB per-block payload limit | high |
| block budget = declared >> 20 | high |
| one decompressor context per 102/6 (per chunk) | high |
| multi-block streams only honour the first block | **medium** — mechanism now known, abort point not traced |
| 1 MB packet size breaks high-offset writes | **low** — confounded by power cycles |
| 4 MB packet size breaks the following walk | **medium** — state interaction plausible, not isolated |

### 33.4 Investigation E — historical observations

**E1. Multi-block stored streams appeared to honour only the first block.**
*Direct:* the parser loops `max(1, declared>>20)` times; a stream with three
blocks but a 33 MB declare has a 33-block budget, so after the real blocks the
zero-filled buffer yields a zero header, which is dispatched to the LZ4 path
with length 0 and fails.
*Plausible:* the abort prevents the chunk from being handed to `blk_bwrite`, so
nothing reaches flash.
*Competing:* the ring/consumer path dropped the partially decoded output.
*Missing:* a trace of the worker's error path and whether output before the
abort is flushed.

**E2. A 4 MB packet disrupted a subsequent walk.**
*Direct:* cmd 100/5 sets `[0xf49e52d0]`; the worker chunks at that size and the
session total is rounded to a multiple of it.
*Plausible:* the walk's 8-byte `put_block` sessions round to 4 MB, so the
receive offset cannot reach the rounded total in the same submission pattern,
stalling the next transfer.
*Competing:* a plain USB/device timeout (the failure was a missing reply).
*Missing:* receive-offset/rounded values captured across the transition.

**E3. 1 MB transfer-size experiments gave inconsistent high-offset results.**
*Direct:* packet size changes chunking and rounding only; it does not change the
block framing.
*Plausible:* high-offset writes depend on the walk emitting 1 MB stored blocks;
with a 1 MB packet the submission pattern changes in a way that can desync the
host's cursor model.
*Competing:* device wedging — the observations were separated by power cycles.
*Missing:* a controlled repeat without power cycling in between.

**E4. Declared session length and decompressed output did not behave as
expected.**
*Direct:* the declaration is an *input* budget and a block-count selector; the
output size is implied by each block's LZ4 stream.
*Plausible:* previous expectations assumed `declared == output size`.
*Competing:* none required.
*Missing:* none — this is now fully explained by §33.1.

### 33.5 Bottom line

The transfer mechanism is **understood**: LZ4/stored block frames, a 1 MB
per-block payload cap, one decompressor context per chunk, and a block budget
derived from the declared length.  What remains **partially understood** is the
error/flush behaviour after an aborted block, and the exact interaction between
the packet data size and the host's walk cursor arithmetic.

---

## 34. Final V3 transport evidence matrix

Static analysis only.  Companion documents: `M35_DECOMPRESSOR_IDENTIFICATION.md`,
`M35_V3_DECOMPRESSION_CALLGRAPH.md`, `M35_V3_FINAL_SEMANTICS.md`.
Model/tests: `model_odin_state.py`, `test_model_odin_state.py` (34 tests).

| # | claim | evidence | confidence |
|---|-------|----------|-----------|
| 1 | command is a 0x400-byte packet, op/sub at +0/+4, stored at 0xf4c9bf14/18 | 0xf4863c6c..0xf4863cb8 | high |
| 2 | session block at 0xf4c9bed8, cleared 0x38 bytes on completion | 0xf4863a20, 0xf4863dbc | high |
| 3 | cmd 100/5 sets packet data size [0xf49e52d0] | 0xf48bc7ec + string 0xf495e7ec | high |
| 4 | context init 0xf48be3dc: 4 slots, 2 rings, 3 mallocs, active flag | 0xf48be3dc..0xf48be58c | high |
| 5 | ring init/write/release at 0xf4936470/64f0/65f4 | bodies read | high |
| 6 | frame = u32le header + payload; bit31 = stored | 0xf48bdfd8..0xf48be050 | high |
| 7 | payload length field is input-side | decoder return compared to it, 0xf48be054 | high |
| 8 | per-block payload cap 0x100000 | 0xf48bdfe0 | high |
| 9 | codec is LZ4 at 0xf493511c | token/offset/match idioms, return at 0xf4936408 | high |
| 10 | decoder output bound = dst + w2, margins 8/0x1a/0xc | 0xf4935148..0xf4935224, 0xf49352c4 | high |
| 11 | decoder enforces no compressed-input bound | x3 never read in 0xf493511c | high |
| 12 | block budget = max(1, round_up(request_len,1MiB) >> 20) | 0xf48bdf68 (`asr x8,x21,#0x14`) | high |
| 13 | decode errors hang the worker (infinite loop) | 0xf48be3bc, 0xf48be3d8 | high |
| 14 | error tail queues a zero-length ring entry before hanging | 0xf48be3a8..0xf48be3bc | high |
| 15 | blk_bwrite only in the chunk loop, never in the decoder | callers of 0xf48474f0 | high |
| 16 | prior blocks stay queued when a later block fails | ring write precedes the hang | medium |
| 17 | single-block staging success because block 1 is drained first | inferred from (16) + observed byte-exact write | medium |
| 18 | 4 MB packet breaks the following walk | transfer completed, next put_block reply lost | medium |
| 19 | 1 MB packet size breaks high-offset writes | confounded by power cycles | low |
| 20 | output capacity per block is 1 MB or page remainder | 0xf48bdff8..0xf48be024 | medium |

### 34.1 Direct answers

* **Output bounds** — `dst` to `dst+w2`; the decoder cannot write past that, and
  each call gets its own `w2` (1 MB or page remainder).  The 1 MB input cap is a
  *caller* check, not a decoder limit.
* **Abort/flush** — a decode error never returns; it queues a zero-length entry
  and spins.  Chunks already queued can still be written; the failing block's
  output cannot.  `blk_bwrite` therefore runs strictly after successful decode.
* **Cursor arithmetic** — packet size bounds the USB chunk; declared length
  bounds the rounded receive total and the block budget; the header bounds the
  input payload; the capacity bounds the output; the walk advances the output by
  1 MB per 8-byte stored-block probe.
* **Historical inconsistencies** — explained by (a) the declared>>20 block
  budget combined with a zero-filled tail, and (b) the packet size feeding the
  chunk/rounding arithmetic.  Observations 18 and 19 remain medium/low
  confidence because no controlled repeat exists.

### 34.2 Status

The transfer mechanism is **understood**.  The remaining uncertainty is
operational rather than structural: consumer-drain timing relative to the hang,
and the packet-size/walk interaction that still lacks a clean controlled test.

---

## 35. Resolution pass: dispatch tables, producer/consumer, walk arithmetic

Static analysis only.  Details in `M35_V3_FINAL_SEMANTICS.md` section E and
`M35_V3_DECOMPRESSION_CALLGRAPH.md` section 9.

### 35.1 Newly established

| # | claim | evidence | confidence |
|---|-------|----------|-----------|
| 21 | op dispatch is a 16-bit table at 0xf498fdc0, base 0xf48bb648, ops 100..106 | 0xf48bb620..0xf48bb644 | high |
| 22 | op 100 -> 0xf48bb648 calls the sub dispatcher 0xf48bc2c4 | table decode + `bl` | high |
| 23 | op-100 sub table at 0xf498fdce, subs 0..12 | 0xf48bc300..0xf48bc324 | high |
| 24 | sub 5 is the packet-data-size command (shared path 0xf48bc788) | 0xf48bc604 conditional -> 0xf48bc788 | high |
| 25 | op 102 -> 0xf48bb680 -> sub dispatcher 0xf48bc898 (bitmask 0x23/0x44/0x88) | 0xf48bc898..0xf48bc918 | high |
| 26 | the decode worker and the flasher are separate call paths | flasher callers, e.g. 0xf48211820 | high |
| 27 | the error tail publishes an 8-byte `(0,w23)` marker to ring B before spinning | 0xf48be3a8..0xf48be3bc | high |
| 28 | queued output is not purged by the abort; the failing block is never queued | ring write precedes the spin | high |
| 29 | the walk's block budget is 1 for any packet size (declared 8) | `max(1,8>>20)` | high |
| 30 | the packet size changes only `chunk=min(packet,rem)` and `rounded` | 0xf4863a20 + worker | high |
| 31 | a 4 MB packet cannot break the walk via framing or budget | (29)+(30) | high |
| 32 | the 4 MB failure was a lost 102/7 reply (transport), not arithmetic | (29)+(30)+(31) + observed timeout | medium |

### 35.2 Historical observations - final classification

| observation | classification |
|---|---|
| multi-block honoured only the first | **explained**: budget `declared>>20`, zero tail -> LZ4 error -> hang; earlier blocks already queued |
| 4 MB packet broke the next walk | **arithmetic excluded**; best remaining explanation is a lost reply (medium) |
| 1 MB size inconsistent high-offset results | **arithmetic excluded**; confounded by power cycles (low) |
| declared vs decompressed length | **explained**: header length is input-side |

### 35.3 Status

Both operational details are resolved at the level the evidence supports:

* **consumer-drain timing** - resolved at the protocol level: the abort
  publishes a marker and preserves queued output; only scheduling is
  undecidable statically.
* **packet-size/walk interaction** - resolved: packet size affects chunking and
  rounding only; it cannot change block framing or the walk budget.  The
  observed 4 MB failure is an operational transport effect, not a design limit.

---

## 36. Correction: block budget and copy length are separate fields

Hardware test of the "matched declaration" hypothesis (stage N stored blocks and
declare N MB so `declared>>20 == N`): **negative** — the staged DRAM stayed
zero.

Static reason, found afterwards (addresses corrected in §38; earlier drafts of
this section had a systematic `0xf48befxx`/`0xf48bdfxx` off-by-`0x1000` typo):

```
0xf48bdf18  ldr  x26,[x20,#0xe98]   ; ring-A entry buffer (0x40 bytes), x20=0xf4ef2000
0xf48bdf1c  ldr  w8,[x26,#0x38]     ; entry valid flag
0xf48bdf24  ldr  w20,[x26,#0x3c]    ; block-budget source (request length, bytes)
0xf48bdf28  ...                     ; budget = max(1, round_up(w20, 1MB) >> 20)
0xf48bdf50  ldp  x1,x2,[x26,#0x20]  ; copy source pointer / length
0xf48bdf54  memcpy(0x898010000, x1, x2)
```

So the worker derives the block budget from `entry+0x3c` and the amount it
copies from `entry+0x20/+0x28`.  The 102/6 argument feeds the session state, but
the ring entry is produced by the CD_SMP submitter, and those two fields are not
the same value.  Declaring N MB therefore does not change the budget to N in the
way the model assumed.

Effect on the published analysis:

* `model_odin_state.parse_frame` now takes an explicit `budget_blocks`
  parameter; the `declared>>20` rule is retained only as the default model of
  the *intent*, not as a proven identity,
* the "matched declaration" staging idea is **disproved** on hardware,
* the staging ceiling stands at ~1 MB of image data per session.

Next static step: find the CD_SMP submitter that fills the 0x40-byte ring entry
and determine what it writes to +0x3c versus +0x28.

---

## 37. Ring-A entry layout and the real budget source

Traced through the submitter chain (see M35_CDSMP_RING_PRODUCER_ANALYSIS.md for
the full instruction-level data-flow table):

```
worker reads ring-A entry (pointer in 0xf4ef2e98, lock 0xf4ef2d88) .. 0xf48bde48
submitter fills a 0x40-byte entry from args (x0..x5) at 0xf4864610:

  entry+0x20 = arg1  (source buffer pointer)
  entry+0x28 = (arg4 == 0) ? arg2 : arg5      ; copy length
  entry+0x30 = arg3                           ; secondary field
  entry+0x38 = arg4                           ; valid flag
  entry+0x3c = arg2                           ; budget source (request length)

worker:
  budget = max(1, round_up(entry[0x3c], 1MB) >> 20) ; 0xf48bdf24..0xf48bdf68
  memcpy(decode_buf, entry[0x20], entry[0x28])       ; 0xf48bdf50..0xf48bdf5c
```

Callers of the submitter (0xf48bb3bc, 0xf48bb458) parse the request from the
Odin packet and pass `arg2` = `ldrsw [request+0x00]` = the **request length**,
not the cmd-102/6 declared size.

Consequences:

* the block budget and the copy length come from the same request length in the
  normal path (arg5 only overrides the copy length when arg4 is non-zero),
* the budget is rounded UP to a whole number of 1 MiB blocks (`(len+0xFFFFF)>>20`),
  not the floor `len>>20` the earlier model used,
* the cmd-102/6 declared size drives the *session* arithmetic (rounding,
  chunking) and the context init, but not the per-entry budget,
* therefore the "declare N MB to get an N-block budget" idea cannot work by
  construction - declaring changes the session, not the entry,
* this fully explains the negative hardware result and closes the staging
  question: with this protocol the per-request payload is bounded by the
  request length, and the practical ceiling stays ~1 MB per session.

Final status of the staging limitation: **understood and closed**.  The port's
verified primitives (EL1 code exec, block I/O, multi-image flashing, gated fuse
payload) stand; a single-session ~37 MB bundle flash is not reachable through
this protocol path.

---

## 38. Producer data-flow table (ring-A entry) — supersedes §36/§37 addresses

The full producer analysis, including the instruction-level data-flow table for
every ring-A entry field, the budget arithmetic, the 102/6 vs 102/7 split, the
context re-initialisation behaviour, and the confidence classification, is in
**`M35_CDSMP_RING_PRODUCER_ANALYSIS.md`**.

Key corrections to the earlier sections (which are retained above as the
historical record):

* the consumer is `0xf48bde48` (the CD_SMP worker), not `0xf48bef18`;
* the entry fields are read at `0xf48bdf18/1c/24/50`, not `0xf48bef18/1c/24/50`;
* the budget is `round_up(request_len, 1MB) >> 20` (min 1), not `request_len >> 20`;
* the ring-A lock/queue object is `0xf4ef2d88`; the entry pointer lives in
  `0xf4ef2e98`; the completion event is `0xf4ef2dd0`;
* the producer is the submit chain `0xf48bc898 (dispatch) -> 0xf48bb310/0xf48bb3cc
  (submit handlers) -> 0xf4864610 (submit_entry) -> 0xf48bdd30 (enqueue) ->
  0xf49364f0 (ring_write)`, not a single function.

---

## 39. Root cause of the staging ceiling: the 32 MiB slot-threshold branch

Hardware-verified (multi-block staging now works byte-exact).

### The actual cause

The "~1 MB per session" ceiling was never the block budget, the copy length, the
receive layer, or an address mapping. It is a branch in the 102/6 handler:

```
0xf48bcb64  cmp  w20, #0x2000001     ; declared vs 32 MiB + 1
0xf48bcb70  b.lo  0xf48bccc0         ; < 32 MiB -> slot-allocator path (hangs)
0xf48bcb74  ...                      ; >= 32 MiB -> "big" path (works)
```

* **`declared < 32 MiB`** (`0xf48bccc0`): calls the slot allocator
  `0xf48645e0`, which hangs on this device — no data is ever decoded, DRAM
  stays zero.
* **`declared >= 32 MiB`** (`0xf48bcb74`): the "big" path, which fixes the
  source pointer `[0xf4ef2a56]` to `0x880010000` and streams the transfer there.
  This is the path `write_mem` always used (it declares `BIG_BEGIN` = 33 MiB),
  which is why single-block writes worked while multi-block `write_matched`
  (declared 3 MiB) did not.

### Why the earlier conclusions were incomplete

* §36/§37 correctly identified that the budget comes from the 102/7 request
  length (`args[1]`), not the 102/6 declared size — but correcting `args[1]`
  alone did not fix the staging, because the declared size was still < 32 MiB
  and the request never reached the decode path.
* The receive layer (`0xf4863a88`) has no 1 MiB limit: it accumulates the full
  declared/rounded total (`0xf4c9bee0` vs `0xf4c9bee8`) and completes only when
  the offset reaches it.
* The decompressor output `0x89a010000` maps to physical `0xc5000000`
  (`outBase`), so the payload read of `0xc5300000` was always the correct
  address.

### The fix (in `work/m35_exec.py` `write_matched`)

Declare `BIG_BEGIN` (33 MiB) to take the "big" path, stream 33 MiB (N blocks +
zero padding), and pass `args[1] = budget` (N × 1 MiB):

```
102/6 declare = 33 MiB   -> "big" path (source = 0x880010000)
102/7 args[1] = budget   -> ceil(budget/1 MiB) blocks decoded
```

### New ceiling and hardware results

* Budget guard `cmp w20,#0x1e00001` caps `args[1]` at **30 MiB** per request.
* Verified: 3 × 512 KiB (ALL MATCH) and 8 × 512 KiB = 4 MiB (ALL MATCH) staged
  byte-exact.
* The ~37 MB re-signed BL bundle therefore needs **2 requests** (e.g. 30 MB +
  7 MB), not 37.

### Address/field clarifications settled by this investigation

* `entry+0x38` is a **decode-enable / skip selector**: `cbz w8,0xf48be060`
  means 0 → drain (no decode), non-zero → decode. 102/5 sets mode 5 →
  `[0xf4ef2c58] = 1`, so decode is active. (Earlier drafts and the consistency
  review had this inverted.)
* Copy length `entry+0x28 = (arg4==0) ? args[1] : [0xf4ef2c54]`; in the decode
  path (arg4 != 0) it is the declared size, not the request length.
* `0xf4ef2a12` is the "mode" field, written by 102/0 (sub 0) and 102/5 (sub 5);
  `COMMAND_MODE` in the client maps to it.

---

## 40. Address mapping reconciled: input vs output are distinct physical regions

The prior §39 wording "decompressor output 0x89a010000 maps to 0xc5000000"
is now **empirically verified** (and the earlier "equals" framing is corrected:
they are related by a non-identity MMU mapping, not the same address).

### Two payloads, two regions

| probe | reads (physical, MMU off) | result |
|---|---|---|
| `payload_scalechk.bin` | `0xc5300000..0xc5680000` (8 x 512 KiB) | decoded output, all 8 chunks byte-exact |
| `payload_v3map.bin` | `0x89a310000..0x89a690000` (8 x 512 KiB) | staged input: chunk6 @ `0x89a310000`, chunk7 @ `0x89a390000`, garbage beyond |

Back-extrapolating the v3map hit, the staged input occupies
`0x89a010000..0x89a410000` (chunk0 at `0x89a010000`).  So:

* **V3 input (staged stream)** is at physical `0x89a010000` (high, DDR download area).
* **Decompression output** is at physical `0xc5000000` (low, the dlexec `outBase`
  DMA buffer).  The walk offset (`0x300000` for `img_base = 0xc5300000`) applies
  to the output cursor, so chunk0 lands at `0xc5000000 + 0x300000 = 0xc5300000`.

### The non-identity mapping

The worker writes `virtual 0x89a010000` (raw instruction decode confirms
`mov x8,#0x9a010000 ; movk x8,#8,lsl#32` = `0x89a010000`), and that virtual
address translates to `physical 0xc5000000`.  The DDR identity map is a
separate table of regions at `0xf49e5990`:

```
0x880000000  0xd800000   attrs 1      (216 MB)
0x890000000  0x800000    attrs 1      (8 MB)
0x89d600000  0x2000000   attrs 1      (32 MB)
```

### Established vs still-open

* **Established (hardware):** decompressed output lands at physical `0xc5000000`;
  staged input is at physical `0x89a010000`; the two are distinct regions.
* **Established (static):** the worker's virtual output is `0x89a010000`; the
  DDR identity regions are `0x880000000/0x890000000/0x89d600000`.
* **Not yet pinned:** the exact EL2/EL3 page-table descriptor carrying
  `virtual 0x89a010000 -> physical 0xc5000000` (the EL1 table at
  `TTBR0_EL1 = 0xf49ea000` is empty; LK runs at EL2/EL3).  The end-to-end
  behavior is established by the payload observation rather than a traced PTE.

Consequence for staging: the decompressed bytes the flash payload reads at
`0xc5300000` are genuinely the worker's output, so the multi-block staging
results (3 x 512 KiB and 8 x 512 KiB, byte-exact) stand.

### Reproducible FNV-1a64 evidence

Test data `scale4m.bin` = 8 chunks of `0x80000` bytes; chunk `i` is the byte
`0x40 + i` repeated `0x80000` times.  FNV-1a64 parameters: offset basis
`0xcbf29ce484222325`, prime `0x100000001b3`.

Independently computed expected hashes:

| chunk | fill byte | expected FNV-1a64 |
|---|---|---|
| 0 | `0x40` | `0x6dc5e5b6e0c22325` |
| 1 | `0x41` | `0x52fbb27935ca2325` |
| 2 | `0x42` | `0x3b37915e02222325` |
| 3 | `0x43` | `0x6aff06dfc98a2325` |
| 4 | `0x44` | `0x272e2713f4e22325` |
| 5 | `0x45` | `0x8b415a11094a2325` |
| 6 | `0x46` | `0xc31d3c00fa422325` |
| 7 | `0x47` | `0x9f0ada24040a2325` |

`payload_scalechk.bin` observed (decoded output region, physical):

| address | observed FNV-1a64 | vs expected |
|---|---|---|
| `0xc5300000` | `0x6dc5e5b6e0c22325` | = chunk 0 |
| `0xc5380000` | `0x52fbb27935ca2325` | = chunk 1 |
| `0xc5400000` | `0x3b37915e02222325` | = chunk 2 |
| `0xc5480000` | `0x6aff06dfc98a2325` | = chunk 3 |
| `0xc5500000` | `0x272e2713f4e22325` | = chunk 4 |
| `0xc5580000` | `0x8b415a11094a2325` | = chunk 5 |
| `0xc5600000` | `0xc31d3c00fa422325` | = chunk 6 |
| `0xc5680000` | `0x9f0ada24040a2325` | = chunk 7 |

`payload_v3map.bin` observed (staged input region, physical):

| address | observed FNV-1a64 | interpretation |
|---|---|---|
| `0x89a310000` | `0xc31d3c00fa422325` | = chunk 6 (input base `0x89a010000`) |
| `0x89a390000` | `0x9f0ada24040a2325` | = chunk 7 |
| `0x89a410000` | `0xa13fd56aba5146b9` | unrelated (past the staged data) |
| `0x89a490000` | `0xe844b16abb1d376d` | unrelated |
| `0x89a510000` | `0xf09b50aee2c00acd` | unrelated |
| `0x89a590000` | `0xc41b8af085c56db9` | unrelated |
| `0x89a610000` | `0xec1b843958a754f4` | unrelated |
| `0x89a690000` | `0x04db591228ea2525` | unrelated |

The v3map read lands on chunk 6 at offset `0x300000` (six chunks of `0x80000`),
so the staged input's chunk 0 sits at `0x89a010000` — six chunks before the
first probed address — confirming the input and output are distinct regions.

---

## 41. MMU Architecture & Software Relocation: Full Resolution of the 0x89a010000 vs 0xc5000000 Path

A deeper static trace of the LK MMU initialization and the worker post-decompression sequence resolves the remaining open question from §40: **why decompressed data staged at high DDR (`0x89a010000`) lands at physical `0xc5000000`**.

There is **no non-identity MMU translation**. Both addresses are true physical addresses in a 1:1 identity-mapped EL1 translation table. The physical relocation from `0x89a010000` to `0xc5000000` is performed by an explicit CPU `memcpy` in the worker.

### 1. LK Execution Level: EL1 (Not EL2/EL3)

Early analysis noted that `TTBR0_EL1` at `0xf49ea000` was empty in the `sboot.bin` file and conjectured that LK ran at EL2/EL3. Disassembly of early boot proves otherwise:
- The page table at `0xf49ea000` resides in the **BSS section** (`0xf49ea000`, file offset `0x2db000`), so it is zero on disk and dynamically populated at boot.
- Function `0xf4821584` initializes the MMU. At `0xf4821594`:
  ```arm64
  0xf4821594: bl    0xf481cadc     // mrs x0, CurrentEL; lsr x0, x0, #2
  0xf4821598: cmp   w0, #1         // assert CurrentEL == 1 (EL1)
  0xf482159c: b.ne  0xf48216f4     // panic / assertion failure (line 0x26)
  ```
- Function `arm64_mmu_map` at `0xf4821388` similarly asserts `CurrentEL == 1` at `0xf48213b4`.
- LK executes entirely in **EL1**.

### 2. Page Table Structure & 1:1 Identity Mapping

The MMU configuration in `0xf4821584`:
- `MAIR_EL1` = `0xff44` (`0xf48215a0`):
  * Attr0 (`0x44`): Normal memory, non-cacheable / write-through.
  * Attr1 (`0xff`): Normal memory, write-back cacheable, read/write-allocate.
- `TCR_EL1` = `0x110000b51c351c` (`0xf48215c8..0xf48215d4`):
  * `TG0` = `00` (4 KB granule).
  * `T0SZ` = `28` (64 - 28 = 36-bit virtual address space, 64 GB max).
  * Translation starts at Level 1 (`TTBR0_EL1 = 0xf49ea000`).
- Translation Table Layout:
  * Level 1 table at `0xf49ea000`: 48 entries (covering 48 GB, up to `0xbffffffff`). Each entry points to a contiguous 4 KB Level 2 table starting at `0xf49eb000` (`L1[i] = 0xf49eb000 + i * 0x1000 | 0x3`).
  * Level 2 tables map memory using **2 MB block descriptors** (`x8 = 0x200000`).

Both DRAM regions are mapped **1:1 identity** (`PA == VA`):
1. **Low DRAM** (`0x80000000..0xf47fffff`, Table 1 entry 3 at `0xf49c1728 + 0x78`):
   * Mapped identity with attributes `0x0020000000000745` (AttrIndx=1 Normal Cached, SH=3 Inner Shareable, AF=1, AP=Read/Write, PXN=1).
   * Covering `0xc5000000` (`OUT_BASE`): L1 index 3 (`0xf49ea018` -> L2 table `0xf49ee000`), L2 index `0x628` (`0xc5000000 // 2MB`).
   * **PTE address:** `0xf49ee140`
   * **PTE descriptor:** `0x00200000c5000745` (`VA 0xc5000000 -> PA 0xc5000000`).
2. **High DRAM** (`0x880000000..0xaffffffff`, Table 1 entry 10 at `0xf49c1728 + 0x190`):
   * Mapped identity with identical attributes `0x0020000000000745`.
   * Covering `0x89a000000` (intermediate decompression buffer): L1 index 34 (`0xf49ea110` -> L2 table `0xf4a0d000`), L2 index `0x44d0` (`0x89a000000 // 2MB`).
   * **PTE address:** `0xf4a0d680`
   * **PTE descriptor:** `0x002000089a000745` (`VA 0x89a000000 -> PA 0x89a000000`).
3. **USB Input Staging Buffer** (`0x898010000..0x89a010000`, 32 MiB, Table 2 entry 0 `CPDN_CACHE`):
   * Mapped identity with attributes `0x0000000000000705`.
   * Note: that range is *not* configured by the 11-region boot table above; the
     base table covers it inside high-DRAM region 10 (`0x880000000..0xaffffffff`,
     attrs `0x745`, PXN=1).  The `0x705` (executable) mapping is installed by a
     **later V3-slot remap** (the one documented in §9), so it is a separate
     descriptor, not part of the initial identity map.

### 3. The Physical Relocation: Software `memcpy` at `0xf48be208`

The full lifecycle of staged data across the three DDR regions:
```
  [ USB RX Stream ]
          |
          v
  0x898010000 (CPDN_CACHE, 32 MiB input window)
          |
          |  lz4_decompress / uncompressed block parse (0xf48bdf88..0xf48be058)
          v
  0x89a010000 (Intermediate decompression buffer, 32 MiB)
          |
          |  memcpy(dst, src, len) at 0xf48be208
          v
  0xc5000000 + walk offset (OUT_BASE, low DRAM staging aperture)
```

Worker assembly instruction sequence (`0xf48be1e4..0xf48be208`):
```arm64
0xf48be1e4: ldur  x20, [x29, #-8]     // x20 = walk offset / cursor (accumulated byte count)
0xf48be1e8: mov   x9, #0x9e010000     // x9[31:0] = 0x9e010000
0xf48be1ec: cmp   w24, #0             // test double-buffering ping-pong selector
0xf48be1f0: mov   w8, #-0x3b000000    // w8 = 0xc5000000 (OUT_BASE, Buffer A)
0xf48be1f4: movk  x9, #8, lsl #32     // x9 = 0x89e010000 (Buffer B)
0xf48be1f8: csel  x25, x8, x9, eq     // if (w24 == 0) x25 = 0xc5000000 else 0x89e010000
0xf48be1fc: add   x0, x25, x20        // x0 = dst = base + walk
0xf48be200: mov   x1, x23             // x1 = src = 0x89a010000 (intermediate buffer)
0xf48be204: mov   x2, x22             // x2 = len = total decompressed bytes
0xf48be208: bl    #0xf485b81c         // memcpy(dst, src, len)
0xf48be20c: ldr   w8, [x26, #0x30]
0xf48be210: add   x23, x22, x20       // update cumulative cursor for next job
0xf48be278: eor   w24, w24, #1        // toggle ping-pong selector (0 <-> 1) for next job
```

Note on register provenance:
- **`w24` (Buffer selector):** Initialized to 0 at function prologue (`0xf48bdecc: mov w24, wzr`), preserved across decompression via stack save/restore (`0xf48bdf70` / `0xf48be07c`), and toggled after completion (`0xf48be278: eor w24, w24, #1`). In any initial or single-request transfer (such as `write_matched`), `w24 == 0`, guaranteeing destination base `0xc5000000`.
- **`x20` (Walk offset):** Loaded from `[x29, #-8]` (cumulative output cursor in bytes). Initialized to 0 (`0xf48bdf00`) and advanced by preceding walks/transfers (`0xf48be210`). For `addr = 0xc5300000` with `OUT_BASE = 0xc5000000`, the 3 MiB walk sets `x20 = 0x300000`.
- **`x22` (Copy length):** Accumulated in the block loop (`0xf48bdfb8: add x22, x23, x22`) in bytes. For eight 512 KiB blocks, `x22 = 0x400000` (4 MiB).
- **`x23` (Source pointer):** Explicitly set to `0x89a010000` at `0xf48be080..0xf48be084` before the copy.
- **`x25` (Destination base):** Selected by `csel` as `0xc5000000` (Buffer A) when `w24 == 0` or `0x89e010000` (Buffer B) when `w24 != 0`.

### 4. Empirical Alignment

This architectural trace aligns every empirical observation:
- **`payload_scalechk.bin`** at physical `0xc5300000`: finds the byte-exact decoded chunks because `memcpy` copied them to `0xc5000000 + 0x300000`.
- **`payload_v3map.bin`** at physical `0x89a310000`: finds chunk 6 and chunk 7 because the intermediate decompression buffer at `0x89a010000` held the unpacked chunks before/during the copy (`0x89a010000 + 6 * 0x80000 = 0x89a310000`).
- **No missing MMU descriptors:** the page table is purely 1:1 identity. Staging succeeds and payloads execute at `0xc5000000` because LK faithfully copies the data there in software.

---

## 42. 38 MB two-request staging verified byte-exact (and a measurement pitfall)

The full uncompressed re-signed BL set now stages in **two** `write_matched`
requests and verifies byte-exact.

### Bundle and split

12 resigned images concatenated (`sboot, ldfw, tzar, tzsw, fld, harx, up_param,
dtp, ssp, keystorage, uh, vbmeta`), zero-padded to `0x2500000`
(38,797,312 bytes) = **74 chunks of `0x80000`**.

| request | bytes | pieces (1 MiB) | budget (`args[1]`) | target |
|---|---|---|---|---|
| 1 | `0x1AF0000` | 27 | 27 | `0xc5300000` |
| 2 | `0xA10000` | 11 (last `0x10000`) | 11 | `0xc6DF0000` |

Session cursor after request 2: `0x2800000 = 0x300000 + 0x2500000`, i.e. the two
requests land **contiguously** at `0xc5300000..0xc7800000`.

### Budget rule that limits the request size

The worker decodes `ceil(budget / 1 MiB)` blocks, and the stream carries a
4-byte header per block, so a request of `L` bytes with `P = ceil(L/1MiB)`
pieces only avoids a trailing zero block when

```
L + 4*P <= P * 1 MiB
```

With 1 MiB pieces that caps a request at about **27.9 MB**, not 30 MB.  A
request of exactly 1 MiB (or any exact `P` MiB) fails this test and would
decode an extra zero header, so the staged sizes are chosen just under the
boundary.

### No ping-pong to buffer B

`w24` (the `csel` buffer selector at `0xf48be1f8`) is only toggled at
`0xf48be278`, which is skipped when `[x26,#0x30] == 0`
(`0xf48be20c: cbz w8, 0xf48be27c`).  Commands 102/6+102/7 set that field to 0,
so every `write_matched` request uses buffer A (`0xc5000000`).  Probes at
`0x89e810000`, `0x89fdf0000` and `0x89e010000` all read the zero-chunk hash
`0xfc31bff590c22325`, i.e. buffer B stayed empty.

### In-device verification

`payload_verifybundle.S` FNV-1a64-hashes each of the 74 chunks, XORs the result
with an embedded expected hash, and accumulates the XOR of all 74 terms into
`x9`.  It writes `x9` eight times at `0xe0000000 + 0x20*k`.  Hardware result:
**all eight copies are 0x0000000000000000**, so all 74 chunks matched exactly.
(The two words at `0xe00000F0`/`0xF8` are the used context frame,
`x30=0xe0001000`, `sp=0xe0100000`, not part of the check.)

### Pitfall: post-reset readback is not trustworthy

The first two verification attempts stored the 74 per-chunk hashes and read
them back *after* the payload reset the device.  That produced 21 apparent
"mismatches" — but every one was within **1-3 bits** of the expected value, the
same chunk indices failed under two completely different request layouts
(2 requests of 27+10 MB vs 10 requests of <=4.5 MB), several "expected" values
were themselves the zero-chunk hash, and a direct read of `0xc6300000`
returned zeros although the in-device hash for that chunk matched the bundle.

Conclusion: the staging was correct all along; the **post-reset** DRAM state is
perturbed (a few bits in the result area, and part of the staged window is
zeroed by the next boot).  Verification of staged data must run **inside the
payload, before the reset** — which is what `payload_verifybundle.S` does.  The
earlier "53/74" result is superseded and was a measurement artifact.

### Operational note

The bootloader serves one LOKE session per download-mode boot.  A USB port
reset does **not** re-arm it on this device; re-entering Download Mode
(Power + Vol Down) does.

---

## 43. Odin Opcode 0x67 (cmd 103) Semantics and Download-Mode Reboot Mechanism

Static reverse-engineering of opcode `0x67` (`process_rqt_close` at
`0xf48bb690`) and LK reset routine `_sys_restart` (`0xf487b7dc`) is documented
in full in **`M35_ODIN_OPCODE_67_ANALYSIS.md`**. This section states the
conclusions that affect the port.

### Key Conclusions

1. **Subcommand `0x01` (`ODIN_RESET`) reboots normally, not to Download Mode**:
   - `0xf48bbb5c` sends the `0x67` reply and calls
     `_sys_restart('N', "ODIN_RESET", "null")`.
   - `_sys_restart` writes `0x12345601` to PMU `INFORM3` (`0x1186080c`) only
     when the reason compares equal to `"download"` (compare at `0xf487b974`,
     write at `0xf487bae8`). `"ODIN_RESET"` takes the log-only branch at
     `0xf487bac8`.
   - Thus `0x67 sub 1` is a normal warm reboot. It does **not** memset the
     staging buffer.

2. **Subcommand `0x02` does not return to Download Mode**:
   - Subcommand `0x02` is unhandled. It falls through to the default branch
     (`0xf48bbbf4` → `0xf48bbec4`), which sends the all-`0xff` NAK packet
     `ff ff ff ff 00 00 00 00`, and leaves device state unchanged.

3. **Only subcommand `0x00` wipes staged DRAM**:
   - On its success path (PARAM item 4 already 0) it first calls
     `memset(0xce800000, 0, 0x7e00000)` (126 MiB) and then
     `memset(0xc5000000, 0, 0x4c00000)` (76 MiB); the memset routine is
     `0xf485bb0c` (`0xf485b81c` is `memcpy`).
   - Subcommand `0x01` does **not** wipe. Calling it after staging loses the
     data only because the device reboots out of Download Mode.
   - The success path is gated on `ubfx w2, w0, #4, #8` of PARAM item 4: if
     bits 4-11 are non-zero (the `0x641` download-failure value gives `0x64`)
     subcommand `0x00` returns a NAK instead of reaching the wipe.

4. **Headless repeat testing requires payload-driven PMU configuration**:
   - No stock Odin USB command passes `"download"` to `_sys_restart`.
   - An EL1 payload can write `0x12345601` to `0x1186080c` (`INFORM3`), then
     set bit 1 of `0x11863c00` to trigger a warm reset.
   - Observed on hardware: our payload reset (bit 1 of `0x11863c00`) returns to
     Download Mode even though no code writes `INFORM3` on that path. The most
     likely cause is the sticky PARAM item 4 download flag. Treat the two
     mechanisms as unproven-equivalent: set `INFORM3` explicitly before a reset
     you depend on, and never clear PARAM item 4 before a fuse.

---

## 44. Pre-fuse flash-payload review: verified hazards and fixes

An independent review of the planned production flash was checked against
`device.pit`, the resigned image set, `payload_multiflash.S` and the earlier
hardware record.

### What the review got right

* **Partition table.** For all 12 images, `sector = PIT.block_start * 8` and
  every image fits its PIT allocation.  Raw total 38,740,824 bytes
  (`0x24F2358`); the staged bundle is zero-padded to `0x2500000`
  (38,797,312 bytes), as in section 42.
  - exact fills: `fld.bin`, `sboot.bin`, `keystorage.bin`, `harx.bin`,
    `ldfw.img`, `tzsw.img`
  - margins: `up_param.bin` 5,201 KiB, `dtp.bin` 1,024 KiB, `uh.bin`
    1,760.5 KiB, `vbmeta.img` 54 KiB, `tzar.img` 511 KiB, `ssp.img` 272 KiB.
* **Verify-buffer collision.** The old payload hardcoded `0xC6000000` for its
  readback buffer.  The staged bundle occupies `0xC5300000..0xC7800000`, so
  `0xC6000000` sits inside the staged data; a readback into it rewrites the
  source bytes of other chunks and makes their comparisons meaningless.
* **In-payload readback crash.** Section 21 already recorded that an MMU-off
  `blk_bread` immediately after `blk_bwrite` crashes the block driver.  The
  old payload's phase 2 therefore could never be a reliable verification step.
* **No abort on write failure.** The old loop OR-ed the error into the status
  word and kept writing later partitions.
* **Reset did not arm Download Mode.** The old payload reset through
  `0x11863c00` without writing `INFORM3`.

### Corrections to the review

* **Repository state.** `origin/master` is `160811d`, not `1a95468`.  The
  opcode-0x67 commit `0e850a6` was amended before it was ever pushed.
* **"0x67 sub 0 and sub 1 both memset."** False.  Only subcommand `0x00`
  wipes, and only on its success path; subcommand `0x01` performs no memset
  (section 43).
* **"A reset without INFORM3 boots normal Android."** Not what this device
  does today.  Our payload reset (bit 1 of `0x11863c00`) returns to Download
  Mode even though no code writes `INFORM3`; the likely cause is the sticky
  PARAM item 4 (section 43).  With a partially written LK the outcome is
  unknown, so arming `INFORM3` is still mandatory.
* **"Status markers survive to the host."** They do not, unless the host reads
  them before the reset or they go through PARAM.  Post-reset DRAM is
  perturbed (section 42), so a DRAM status mailbox is not dependable evidence.

### Fixes applied

* `payload_multiflash.S` now takes the verify-buffer address from table
  header `+0x00`; `0` disables phase 2 entirely.  The readback phase is
  opt-in (`--verify`) and prints a warning.
* The first failed `blk_bwrite` stops all further writes.  Results:
  `0xE0002000` = OR of the write returns, `0xE0002020` = `0x600d` (ok) or
  `0xdead` (write failed), `0xE0002024` = writes-phase marker.
* `INFORM3` is armed with `0x12345601` before the reset.
* Before reset, both payloads call `param_set(0x30, status, save=1)`
  (`0xf485e5e0`) as a durable status attempt.  **Correction (section 45):**
  this does **not** persist from the MMU-off payload; only the MMU-on gadget
  path commits the save.  The result channel in practice is the DRAM mailbox
  at `0xE0002000` (stable across warm resets, section 45).  `0x600d` = all
  writes ok, `0xdead` = a write failed.
* `build_flash_table()` writes `sboot.bin` **last**, so a failure in any other
  partition leaves LK intact and Download Mode recoverable.
* `payload_writeonly.S` gets the same abort and `INFORM3` behaviour.
* `port_flash.py` refuses `--set resigned` without `--yes` and states that the
  resigned set only boots after the KEY2 fuse.

One gap that the review did not list: the full set could not be staged through
`multi_flash` at all.  `matched=True` issued a single `write_matched` of 38 MB,
which exceeds the ~27.9 MB budget cap, and the default path issued ~95 separate
`write_mem` transfers, far past the session's practical transfer budget.  The
staged data is now split by `split_matched()` with the same rule as section 42
(`L + 4*ceil(L/1MiB) <= ceil(L/1MiB)*1MiB`), so the 38 MB set goes out as two
contiguous requests.  `port_flash.py` uses `matched=True` accordingly.  This
path is wired but has not been run on hardware yet; the stock-set test below is
its first exercise.

### Safe order from here

1. Stage the 38 MB bundle and verify it in DRAM pre-reset
   (`payload_verifybundle`, section 42) — **done, hardware-verified**.
2. Flash the **stock** set back to its own partitions (content-identical) with
   the write-only payload, re-enter Download Mode, and read the partitions back
   in a separate host session — **done, hardware-verified (section 45)**.
3. Only after that, and only with explicit go-ahead, do the resigned set.
   The resigned LK is not accepted by BL1 until KEY2 is fused, so fuse and
   flash must stay in the same gated session (section 19.4).

---

## 45. Hardware qualification run: LUN 1/4 probes + stock-set full flash (PASS)

Read-only analysis had left two hardware blind spots blocking production flash:
(a) whether LUN 1 (`FLD`) and LUN 4 (`LDFW`) accept `blk_bwrite` at all, and
(b) whether the 38 MB / 46-chunk MMU-off write path sustains without a driver
stall.  Both were retired on hardware this session.

### Result channel (correcting section 12)

* The intended durable channel, `param_set(0x30, status, save=1)` from the
  MMU-off payload, **does not persist** (see the section-12 correction).
* The **DRAM mailbox at `0xE0002000`** was used instead and proved stable
  across multiple payload warm resets (bit 1 of `0x11863c00`): `blk_bread`
  return and the FNV-32 result read back identical on repeated sessions.
  This contradicts the section-12 "DRAM does not survive" observation, which
  was made at a different address; treat `0xE0002000` as the result location.

### Read-identical-write probe (payload_lunprobe.bin)

Per (lun, sector): `blk_bread` -> FNV-1a-32 -> `blk_bwrite`(identical bytes) ->
re-read -> compare, with each phase a separate payload run (section 21 forbids
MMU-off `blk_bread` immediately after `blk_bwrite`).

| Target | LUN | pre-write hash | `bwrite` ret | post-write hash | stock image hash | verdict |
|:---|:---:|:---:|:---:|:---:|:---:|:---:|
| `FLD` | 1 | `0x0ba41e4e` | 0 | `0x0ba41e4e` | `0x0ba41e4e` | **PASS** |
| `LDFW` | 4 | `0x1ff84b68` | 0 | `0x1ff84b68` | `0x1ff84b68` | **PASS** |

The pre/post hashes match the host-computed FNV-1a-32 of `fld.bin[0:512]` and
`ldfw.img[0:512]` exactly, which (i) proves `blk_bread` on LUN 1/4 and the
payload's hash loop, and (ii) proves the writes were byte-preserving.  So LUN 1
and LUN 4 are **not** hardware write-protected and accept `blk_bwrite`.

### Stock-set full flash (stock_flash.py -> multi_flash, matched=True, writeonly)

Wrote the 12 stock images back to their own partitions (content-identical),
46 chunks, `sboot.bin` last.  Device reset to Download Mode (no brick) and the
three critical sectors read back byte-identical to stock:

| Sector | LUN | read hash | stock hash | verdict |
|:---|:---:|:---:|:---:|:---:|
| `FLD` | 1 | `0x0ba41e4e` | `0x0ba41e4e` | MATCH |
| `LDFW` | 4 | `0x1ff84b68` | `0x1ff84b68` | MATCH |
| `sboot` (0x14000) | 0 | `0x0c2167b4` | `0x0c2167b4` | MATCH |

This hardware-verifies the sustained multi-chunk MMU-off write path
(previously "unproven"), the `sboot`-last order, and the abort-on-error +
`INFORM3` reset behaviour.  The "sustained 38 MB write" and "LUN 1/4 write
access" rows in the readiness matrix now move to **Hardware-Proven**.

### Bugs found and fixed during the run

* **`stage_matched_bytes` block size.** It called `write_matched` with the
  default `block=0x80000` (512 KiB), but `split_matched`'s budget rule
  (`L + 4*ceil(L/1MiB) <= ceil(L/1MiB)*1MiB`) assumes 1 MiB stored blocks.
  With 512 KiB blocks the piece count doubles and the budget hits the 30 MiB
  guard (`budget 0x3600000 >= 0x1e00001`), aborting before any write.  Fixed
  to `block=0x100000`, matching `stage_bundle` (section 42).  The 38 MB set
  goes out as `0x1af0000 + 0xa02600` (the section-42 `0xa10000` was the V3
  `0x2500000`-padded total; the actual 512-padded stage is `0x24f2600`).
* **Session lifecycle.** A payload warm reset re-enters Download Mode (fresh
  LOKE session); a host read (`read_mem`) does **not** reset and spends the
  session, leaving the device stuck until a physical reboot.  `read_and_reset`
  therefore reads results and then runs a minimal reset payload
  (`payload_reset.bin`) to re-arm, one session per process (the proven model;
  same-process re-open after reset is flaky on this device).

### Operator observation

After the LUN-1 probe the device briefly showed an LK "keys error" page before
settling into Download Mode.  Since `h1 == h2 ==` the stock hash, `FLD` was
byte-intact; this is the normal warm-reset re-entry (PARAM item 4 `0x641`),
not corruption.

### Status after this run

* Device: **unfused**, stock DZE3 content, in Download Mode.
* The only remaining gate before the KEY2 fuse is operator go-ahead plus a
  fresh keyset; the resigned set must be fused-and-flashed in one session.
