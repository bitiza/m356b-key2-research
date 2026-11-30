#!/usr/bin/env python3
"""Offline tests for the fused-flash host driver (no hardware, no keys).

Verifies build_otp_data and build_fuseflash_table produce exactly what
payload_fuseflash.S expects.  Written in unittest style so it runs under both
`python3 -m unittest discover` and `pytest`.
"""
import hashlib
import hmac
import os
import struct
import unittest
import zlib

import fuse_flash as ff


SYNTHETIC_KEY = bytes(range(0x20, 0x40))  # 32 bytes
OTHER_KEY = bytes(range(0x40, 0x60))      # 32 bytes, different
IMG_BASE = 0xC5300000


def build_fld(key: bytes, st1_blob: bytes = b"\x00" * 524) -> bytes:
    """Minimal ST1 fld.bin with an embedded HMAC for the cross-check test."""
    size = 4096  # 8 sectors
    fld = bytearray(size)
    struct.pack_into("<I", fld, 0, size // 512)
    foot = size - ff.ST1_FOOTER
    fld[foot + 1288:foot + 1812] = st1_blob
    fld[foot + 1812:foot + 1844] = \
        hmac.new(key, st1_blob[:136], hashlib.sha512).digest()[:32]
    return bytes(fld)


class KeyMatchTests(unittest.TestCase):
    def test_matching_key_passes(self):
        ff.verify_key_matches_fld(SYNTHETIC_KEY, build_fld(SYNTHETIC_KEY))

    def test_mismatched_key_rejected(self):
        # the #20 failure: key and image from different keysets
        with self.assertRaises(ValueError):
            ff.verify_key_matches_fld(OTHER_KEY, build_fld(SYNTHETIC_KEY))

    def test_garbage_fld_rejected(self):
        with self.assertRaises(ValueError):
            ff.verify_key_matches_fld(SYNTHETIC_KEY, b"\x00" * 4096)

    def test_wrong_key_size_rejected(self):
        with self.assertRaises(ValueError):
            ff.verify_key_matches_fld(b"\x00" * 31, build_fld(SYNTHETIC_KEY))


def synth_images():
    return [
        ("fld.bin", bytes(0x3000), 0x0, 1),
        ("sboot.bin", bytes(0x5000), 0x14000, 0),
        ("up_param.bin", bytes(0x1234), 0x1C000, 0),
    ]


class OtpDataTests(unittest.TestCase):
    def test_layout(self):
        otp = ff.build_otp_data(SYNTHETIC_KEY)
        self.assertEqual(len(otp), 192)
        self.assertEqual(otp[0:32], SYNTHETIC_KEY)
        self.assertEqual(struct.unpack_from("<I", otp, 0x80)[0], 0x20)
        self.assertEqual(struct.unpack_from("<I", otp, 0x84)[0],
                         zlib.crc32(SYNTHETIC_KEY) & 0xFFFFFFFF)
        self.assertTrue(not any(otp[0x20:0x80]))   # 96-byte pad zero
        self.assertTrue(not any(otp[0x88:0xC0]))   # 24-byte reserved zero

    def test_rejects_wrong_key_size(self):
        with self.assertRaises(ValueError):
            ff.build_otp_data(b"\x00" * 31)
        with self.assertRaises(ValueError):
            ff.build_otp_data(b"\x00" * 33)


class TableTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.table, cls.staged, cls.entries = ff.build_fuseflash_table(
            synth_images(), IMG_BASE)

    def test_magic(self):
        self.assertEqual(struct.unpack_from("<I", self.table, 0x00)[0], ff.MAGIC)

    def test_count_and_total_bytes(self):
        n = struct.unpack_from("<I", self.table, 0x04)[0]
        tot = struct.unpack_from("<I", self.table, 0x08)[0]
        self.assertEqual(n, len(self.entries))
        self.assertEqual(tot, len(self.staged))

    def test_expected_fnv_matches_staged(self):
        exp = struct.unpack_from("<I", self.table, 0x0C)[0]
        self.assertEqual(exp, ff.fnv32(self.staged))

    def test_sboot_written_last(self):
        self.assertEqual(os.path.basename(self.entries[-1][4]), "sboot.bin")

    def test_entry_layout(self):
        for i, (a, sec, sz, lun, _label) in enumerate(self.entries):
            ea, esec, esz, elun = struct.unpack_from(
                "<QIII", self.table, 0x10 + i * 32)
            self.assertEqual((ea, esec, esz, elun), (a, sec, sz, lun))

    def test_sources_within_bounds(self):
        # every entry's [src, src+bytes) must lie inside the staged window
        for a, _sec, sz, _lun, _label in self.entries:
            self.assertGreaterEqual(a, IMG_BASE)
            self.assertLessEqual(a + sz, IMG_BASE + len(self.staged))
            self.assertTrue(0 < sz <= 0xFF000)

    def test_lun_and_sector_plausible(self):
        for _a, sec, _sz, lun, _label in self.entries:
            self.assertIn(lun, (0, 1, 4))
            self.assertEqual(sec % 8, 0)  # sector aligned to 4 KiB

    def test_fnv_detects_tamper(self):
        # flip one byte in the staged bundle -> expected hash must change
        tampered = bytearray(self.staged)
        tampered[0] ^= 0xFF
        self.assertNotEqual(ff.fnv32(bytes(tampered)),
                            ff.fnv32(self.staged))


class FnvTests(unittest.TestCase):
    def test_known_vector(self):
        # FNV-1a-32 of "a" == 0xe40c292c
        self.assertEqual(ff.fnv32(b"a"), 0xE40C292C)
        # empty -> basis
        self.assertEqual(ff.fnv32(b""), 0x811C9DC5)


class StageBlobTests(unittest.TestCase):
    """The single-blob layout must place ctx/payload/otp exactly where the
    payload and the LOKE chain expect them."""

    def test_layout_with_otp(self):
        ctx = bytes(range(0x40)).ljust(0x110, b"\xaa")
        payload = b"\x11" * 40
        otp = bytes(range(192))
        blob = ff.build_stage_blob(ctx, payload, otp)
        self.assertEqual(blob[0:0x110], ctx)
        off = ff.LOADER_ADDR - ff.CTX_ADDR
        self.assertEqual(blob[off:off + len(payload)], payload)
        ooff = ff.OTP_ADDR - ff.CTX_ADDR
        self.assertEqual(blob[ooff:ooff + len(otp)], otp)
        self.assertGreaterEqual(len(blob), ooff + len(otp))

    def test_layout_without_otp(self):
        ctx = b"\x01" * 0x110
        payload = b"\x22" * 16
        blob = ff.build_stage_blob(ctx, payload, None)
        off = ff.LOADER_ADDR - ff.CTX_ADDR
        self.assertEqual(blob[off:off + len(payload)], payload)
        self.assertLess(len(blob), ff.OTP_ADDR - ff.CTX_ADDR)

    def test_ctx_overlap_rejected(self):
        with self.assertRaises(ValueError):
            ff.build_stage_blob(b"\x00" * 0x1001, b"x")

    def test_blob_size_guard(self):
        with self.assertRaises(ValueError):
            ff.build_stage_blob(b"\x00" * 0x110, b"x" * 0x100000)


if __name__ == "__main__":
    unittest.main()
