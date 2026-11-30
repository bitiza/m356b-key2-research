#!/usr/bin/env python3
"""Fused-flash host driver: tie the fresh-key candidate images to payload_fuseflash.S.

This is the IRREVERSIBLE KEY2 fuse + resigned-set flash, in ONE session.

It builds the table format that payload_fuseflash.S expects and stages:
    0xC5200000  flash table (magic 0x45535546 + count + total_bytes + expected_fnv32)
    0xC5300000  staged resigned bundle (contiguous, sboot.bin written LAST)
    0xE0002000  otp_data (KEY2 + crc32, 192 bytes, 64-byte aligned)
    0xE0001000  payload_fuseflash.bin (MMU-off)

Nothing here authorizes the fuse; that requires `--irreversible` plus an
operator decision.  The payload itself enforces the pre-flight validation
boundary and halts (never resets) on any post-fuse failure.
"""
import argparse
import hashlib
import hmac
import os
import struct
import sys
import time
import zlib

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import m35_exec
from images_spec import SPEC

TABLE_ADDR = 0xC5200000
IMG_BASE = 0xC5300000
CTX_ADDR = 0xE0000000
LOADER_ADDR = 0xE0001000
STACK_ADDR = 0xE0100000
OTP_ADDR = 0xE0002000
STATUS_ADDR = 0xE0003000
MAGIC = 0x45535546  # "FUSE" (little-endian)
PAYLOAD = "payload_fuseflash.bin"

def fnv32(data: bytes) -> int:
    h = 0x811C9DC5
    for b in data:
        h = ((h ^ b) * 0x01000193) & 0xFFFFFFFF
    return h


ST1_FOOTER = 2360


def verify_key_matches_fld(key: bytes, fld: bytes) -> None:
    """Reject a KEY2/image mismatch (the SVE-2026-3546 issue #20 failure).

    The fused KEY2 must equal the HMAC secret embedded in the re-signed
    fld.bin: HMAC-SHA512(KEY2, st1_pub[:136])[:32] == fld.bin ST1 footer HMAC.
    This closes the cross-consistency gap the CRC32/FNV checks alone cannot
    see (a key and an image that are each internally valid but mutually wrong).
    """
    if len(key) != 32:
        raise ValueError(f"KEY2 must be 32 bytes, got {len(key)}")
    size = struct.unpack_from("<I", fld, 0)[0] * 512   # bl1.bin (ST1) length
    foot = size - ST1_FOOTER
    # the ST1 footer lives in the leading bl1.bin segment, not at fld.bin's end
    if size > len(fld) or size < ST1_FOOTER:
        raise ValueError("fld.bin is not a valid ST1 image")
    st1 = fld[foot + 1288:foot + 1812]          # 524-byte pub blob
    want = hmac.new(key, st1[:136], hashlib.sha512).digest()[:32]
    got = fld[foot + 1812:foot + 1844]
    if not hmac.compare_digest(want, got):
        raise ValueError(
            "KEY2 does not match the ST1 HMAC in fld.bin — the key and images "
            "are from different keysets (do NOT fuse); re-run sign_bl with "
            "this key or point --keys-dir at the matching keyset")


def build_otp_data(key: bytes) -> bytes:
    """Build the 192-byte otp_data structure (audit section 2.3)."""
    if len(key) != 32:
        raise ValueError(f"KEY2 must be 32 bytes, got {len(key)}")
    otp = bytearray(192)
    otp[0:32] = key
    struct.pack_into("<I", otp, 0x80, 0x20)                 # key_len
    struct.pack_into("<I", otp, 0x84, zlib.crc32(key) & 0xFFFFFFFF)  # checksum
    return bytes(otp)


def build_fuseflash_table(images, img_base=IMG_BASE):
    """Build the fused-flash table (magic header) + staged bundle + entries.

    ``images`` is a list of ``(label, data, sector, lun)``.  Returns
    ``(table, staged, entries)``.
    """
    # reuse the proven chunking (pad-to-512, split at 0xFF000, sboot.bin last)
    _old, blobs, _verify, entries = m35_exec.build_flash_table(images, img_base)
    staged = b"".join(chunk for _addr, chunk in blobs)
    total_bytes = len(staged)
    expected = fnv32(staged)

    tbl = bytearray(0x10 + len(entries) * 32)
    struct.pack_into("<I", tbl, 0x00, MAGIC)
    struct.pack_into("<I", tbl, 0x04, len(entries))
    struct.pack_into("<I", tbl, 0x08, total_bytes)
    struct.pack_into("<I", tbl, 0x0C, expected)
    for i, (a, sec, sz, lun, _label) in enumerate(entries):
        struct.pack_into("<QIII", tbl, 0x10 + i * 32, a, sec, sz, lun)
    return bytes(tbl), staged, entries


def build_stage_blob(ctx: bytes, payload: bytes, otp=None) -> bytes:
    """One contiguous staging blob from CTX_ADDR.

    Layout: ctx at +0x0, payload at +0x1000, otp_data at +0x2000.  Keeping
    this as a single write_mem avoids an extra 33 MB big_transfer, which is
    the only structural difference from the proven multi_flash path.
    """
    if len(ctx) > LOADER_ADDR - CTX_ADDR:
        raise ValueError("context overlaps payload slot")
    ln = (LOADER_ADDR - CTX_ADDR) + len(payload)
    if otp is not None:
        ln = max(ln, (OTP_ADDR - CTX_ADDR) + len(otp))
    if ln > 0x100000 - 0x10:
        raise ValueError(f"staging blob too large ({ln:#x})")
    blob = bytearray(ln)
    blob[0:len(ctx)] = ctx
    off = LOADER_ADDR - CTX_ADDR
    blob[off:off + len(payload)] = payload
    if otp is not None:
        off = OTP_ADDR - CTX_ADDR
        blob[off:off + len(otp)] = otp
    return bytes(blob)


def load_images(images_dir: str):
    specs = [(os.path.join(images_dir, name), sec, lun) for name, sec, lun in SPEC]
    for path, _, _ in specs:
        if not os.path.exists(path):
            raise SystemExit(f"missing {path}")
    return [(path, open(path, "rb").read(), sec, lun) for path, sec, lun in specs]


STATUS_NAMES = {0x0: "<none>", 0x100: "entry", 0x110: "preflight-ok",
                0x120: "key2-written", 0x130: "key2-enabled",
                0x140: "flash-start", 0x150: "flash-done", 0x1FF: "aborted"}
ABORT_REASONS = {1: "magic", 2: "count", 3: "bundle-hash", 4: "otp-crc",
                 5: "otp-pad", 6: "otp-len", 7: "entry-bounds",
                 8: "write-key2", 9: "enable-key2", 10: "flash-fail"}


def read_status(trace=False, attempts=6):
    """Read the payload mailbox from a fresh session after the reset.

    This is the diagnostic that was missing from the first attempt: read it
    immediately, before any other payload can reuse the same DRAM.
    """
    try:
        s = m35_exec.open_session(trace, attempts=attempts, delay=3)
    except SystemExit:
        print("[status] no session — device did not re-enumerate "
              "(HALT after fuse, or bricked)", flush=True)
        return None
    s.scratch = s.part(b"UL_KEYS")
    s.invoke = s.scratch
    v = struct.unpack("<6I", s.read_mem(STATUS_ADDR, 24))
    print(f"[status] marker={v[0]:#x} ({STATUS_NAMES.get(v[0], '?')}) "
          f"ret16={v[1]:#x} ret17={v[2]:#x} read101={v[3]:#x} "
          f"reason={v[4]} ({ABORT_REASONS.get(v[4], '?')}) "
          f"detail={v[5]:#x}", flush=True)
    # re-arm in place so the next process can claim the session without a
    # physical reboot (a read-only process otherwise consumes the enumeration)
    if os.path.exists("payload_reset.bin"):
        s.run_loader("payload_reset.bin")
    return v


def stage_and_run(s, table, staged, otp, payload_path=PAYLOAD):
    """Stage a table (+ optional bundle + optional otp_data) and run the
    payload in ONE session.  Returns 0 if the device reset (payload took)."""
    payload = open(payload_path, "rb").read()
    ctx = bytearray(0x110)
    for off, val in ((0xF0, LOADER_ADDR), (0xF8, STACK_ADDR),
                     (0x100, m35_exec.MMU_DISABLE),
                     (0x108, m35_exec.SPSR_EL1H_MASKED)):
        struct.pack_into("<Q", ctx, off, val)
    blob = build_stage_blob(bytes(ctx), payload, otp)

    s.enter_compressed()
    cur = 0
    cur = s.write_mem(cur, TABLE_ADDR, table)
    if staged:
        cur = s.stage_matched_bytes(cur, IMG_BASE, staged)
    cur = s.write_mem(cur, CTX_ADDR, blob)
    cur = s.write_mem(cur, STACK_ADDR,
                      struct.pack("<QQQQ", 0, m35_exec.RESET_STUB, 0, 0))
    s.write_mem(cur, m35_exec.REPLY_PTR, struct.pack("<Q", CTX_ADDR)[:6])
    s.reset_cursor()

    print("[fuse_flash] arming payload...", flush=True)
    try:
        s.write_mem(0, m35_exec.TX_TRAMPOLINE,
                    struct.pack("<Q", m35_exec.CONTEXT_RESTORE))
    except (m35_exec.usb.core.USBError, RuntimeError) as e:
        print(f"[fuse_flash] arming ended: {type(e).__name__}", flush=True)
    time.sleep(2)
    try:
        s.cmd(101, 9, timeout=5000)
    except (m35_exec.usb.core.USBError, RuntimeError):
        pass
    time.sleep(12)
    try:
        s.cmd(100, 0, timeout=5000)
        print("[fuse_flash] device still answering -> chain did not take",
              flush=True)
        return 1
    except (m35_exec.usb.core.USBError, RuntimeError):
        print("[fuse_flash] device reset -> payload executed", flush=True)
        return 0


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--keys-dir", required=True,
                    help="directory containing hmac.bin (e.g. <work>/fresh_keys)")
    ap.add_argument("--images-dir", required=True,
                    help="directory of candidate images (e.g. <work>/fresh_candidate_images)")
    ap.add_argument("--dry-run", action="store_true",
                    help="build + verify everything locally; no device, no fuse")
    ap.add_argument("--irreversible", action="store_true",
                    help="REQUIRED to actually fuse: I understand KEY2 is one-shot")
    ap.add_argument("--selftest", action="store_true",
                    help="SAFE: stage an INVALID table so PRE-FLIGHT 1 must fail; "
                         "proves the payload executes, cannot fuse")
    ap.add_argument("--selftest-large", action="store_true",
                    help="SAFE: like --selftest but also stages the real 38 MB "
                         "bundle; isolates large-staging corruption")
    ap.add_argument("--trace", action="store_true")
    a = ap.parse_args()

    key_path = os.path.join(a.keys_dir, "hmac.bin")
    key = open(key_path, "rb").read()
    otp = build_otp_data(key)

    images = load_images(a.images_dir)
    # cross-consistency gate (issue #20): the key must match the re-signed fld.bin
    verify_key_matches_fld(key, images[0][1])

    table, staged, entries = build_fuseflash_table(images)

    # ---- local verification (always, before any hardware) ----
    n = struct.unpack_from("<I", table, 0x04)[0]
    tot = struct.unpack_from("<I", table, 0x08)[0]
    exp = struct.unpack_from("<I", table, 0x0C)[0]
    assert struct.unpack_from("<I", table, 0x00)[0] == MAGIC
    assert n == len(entries) and 1 <= n <= 46
    assert tot == len(staged)
    assert exp == fnv32(staged)
    crc = struct.unpack_from("<I", otp, 0x84)[0]
    assert crc == (zlib.crc32(key) & 0xFFFFFFFF)
    assert struct.unpack_from("<I", otp, 0x80)[0] == 0x20

    print(f"[fuse_flash] {len(entries)} chunks, {len(staged):#x} bytes staged, "
          f"key crc32={crc:#010x}, bundle fnv32={exp:#010x}", flush=True)
    write_order = []
    for e in entries:
        write_order.append(os.path.basename(e[4]))
    print(f"[fuse_flash] write order: {', '.join(write_order)}", flush=True)
    last = os.path.basename(entries[-1][4])
    assert last == "sboot.bin", f"sboot.bin must be written last, got {last}"

    if a.dry_run:
        print("[fuse_flash] dry-run: table + otp_data + bundle verified locally; "
              "no device contacted, nothing fused", flush=True)
        return 0

    if not os.path.exists(PAYLOAD):
        raise SystemExit(f"missing {PAYLOAD}")

    # ---- SAFE hardware self-test: zero table => PRE-FLIGHT 1 must fail ----
    # Exercises the exact staging path (table + otp_data + payload) and proves
    # the payload executes, without any possibility of fusing.
    if a.selftest or a.selftest_large:
        s = m35_exec.open_session(a.trace)
        s.scratch = s.part(b"UL_KEYS")
        s.invoke = s.scratch
        print(f"[ok] scratch dev={s.scratch[0]} id={s.scratch[1]}", flush=True)
        mode = "large " if a.selftest_large else ""
        print(f"[selftest] staging {mode}INVALID table + otp_data + payload "
              "(magic=0 => abort, no fuse possible)", flush=True)
        rc = stage_and_run(s, bytes(0x100),
                           staged if a.selftest_large else b"", otp)
        if rc != 0:
            print("[selftest] FAIL: chain did not take", flush=True)
            return rc
        v = read_status(a.trace)
        if v is None:
            return 2
        ok = (v[0] == 0x1FF and v[4] == 1)
        print(f"[selftest] {'PASS' if ok else 'FAIL'}: expected marker=0x1ff "
              f"reason=1 (magic); got marker={v[0]:#x} reason={v[4]}", flush=True)
        return 0 if ok else 3

    if not a.irreversible:
        raise SystemExit(
            "[fuse_flash] refusing: KEY2 fusing is IRREVERSIBLE and one-shot. "
            "Re-run with --irreversible only after the runbook has been reviewed "
            "and the operator authorizes it.")

    # ---- hardware: one session, no reboot between fuse and flash ----
    s = m35_exec.open_session(a.trace)
    s.scratch = s.part(b"UL_KEYS")
    s.invoke = s.scratch
    print(f"[ok] scratch dev={s.scratch[0]} id={s.scratch[1]}", flush=True)

    print("[fuse_flash] staging table + bundle + otp_data + payload...", flush=True)
    rc = stage_and_run(s, table, staged, otp)
    if rc != 0:
        return rc
    print("[fuse_flash] payload took; reading status immediately...", flush=True)
    read_status(a.trace)
    return 0


if __name__ == "__main__":
    sys.exit(main())
