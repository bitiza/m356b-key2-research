#!/usr/bin/env python3
"""Regression tests for the flash descriptor table (synthetic, no hardware)."""
import os
import struct
import unittest

import m35_exec as m


IMG_BASE = 0xC5300000
TABLE_ADDR = 0xC5200000

# Real DZE3 image sizes (bytes) from the resigned set / device.pit.
REAL_SIZES = {
    "fld.bin": 0x400000,
    "sboot.bin": 0x800000,
    "up_param.bin": 0x2EBB10,
    "keystorage.bin": 0x80000,
    "harx.bin": 0x300000,
    "dtp.bin": 0x200000,
    "uh.bin": 0x47DA8,
    "vbmeta.img": 0x2790,
    "ldfw.img": 0x800000,
    "tzsw.img": 0x200000,
    "tzar.img": 0x580310,
    "ssp.img": 0xBC000,
}

SPEC = [
    ("fld.bin", 0x0, 1),
    ("sboot.bin", 0x14000, 0),
    ("up_param.bin", 0x1C000, 0),
    ("keystorage.bin", 0x20000, 0),
    ("harx.bin", 0x3C400, 0),
    ("dtp.bin", 0x3DC00, 0),
    ("uh.bin", 0x3F400, 0),
    ("vbmeta.img", 0xFD480, 0),
    ("ldfw.img", 0x0, 4),
    ("tzsw.img", 0x4000, 4),
    ("tzar.img", 0x5000, 4),
    ("ssp.img", 0x8000, 4),
]


def small_images():
    return [
        ("resigned/fld.bin", bytes(0x400000), 0x0, 1),
        ("resigned/sboot.bin", bytes(0x800000), 0x14000, 0),
        ("resigned/up_param.bin", bytes(0x2EBB10), 0x1C000, 0),
        ("resigned/keystorage.bin", bytes(0x80000), 0x20000, 0),
        ("resigned/harx.bin", bytes(0x300000), 0x3C400, 0),
        ("resigned/dtp.bin", bytes(0x200000), 0x3DC00, 0),
        ("resigned/uh.bin", bytes(0x47DA8), 0x3F400, 0),
        ("resigned/vbmeta.img", bytes(0x2790), 0xFD480, 0),
        ("resigned/ldfw.img", bytes(0x800000), 0x0, 4),
        ("resigned/tzsw.img", bytes(0x200000), 0x4000, 4),
        ("resigned/tzar.img", bytes(0x580310), 0x5000, 4),
        ("resigned/ssp.img", bytes(0xBC000), 0x8000, 4),
    ]


class FlashTableTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.tbl, cls.blobs, cls.verify_addr, cls.entries = \
            m.build_flash_table(small_images(), IMG_BASE)
        cls.tbl_v, cls.blobs_v, cls.verify_v, cls.entries_v = \
            m.build_flash_table(small_images(), IMG_BASE, verify=True)

    def test_verify_disabled_by_default(self):
        self.assertEqual(struct.unpack_from("<Q", self.tbl, 0)[0], 0)
        self.assertEqual(self.verify_addr, 0)

    def test_count_matches_entries_and_stride(self):
        count = struct.unpack_from("<I", self.tbl, 8)[0]
        self.assertEqual(count, len(self.entries))
        self.assertEqual(len(self.tbl), 0x10 + count * 32)

    def test_table_does_not_reach_staged_data(self):
        self.assertLessEqual(TABLE_ADDR + len(self.tbl), IMG_BASE)

    def test_sboot_is_written_last(self):
        names = [os.path.basename(e[4]) for e in self.entries]
        last = names.index("sboot.bin")
        self.assertTrue(all(n == "sboot.bin" for n in names[last:]))
        self.assertNotIn("sboot.bin", names[:last])

    def test_other_images_keep_their_order(self):
        names = [os.path.basename(e[4]) for e in self.entries
                 if os.path.basename(e[4]) != "sboot.bin"]
        uniq = []
        for n in names:
            if not uniq or uniq[-1] != n:
                uniq.append(n)
        expected = [os.path.basename(n) for n, _, _ in SPEC
                    if os.path.basename(n) != "sboot.bin"]
        self.assertEqual(uniq, expected)

    def test_sources_are_contiguous_from_img_base(self):
        a = IMG_BASE
        for src, chunk in self.blobs:
            self.assertEqual(src, a)
            a += len(chunk)
        self.assertEqual(a, self.blobs[-1][0] + len(self.blobs[-1][1]))

    def test_sector_scales_with_offset(self):
        # up_param is chunked because it exceeds 0xFF000 bytes.
        rows = [e for e in self.entries if e[4].endswith("up_param.bin")]
        self.assertGreater(len(rows), 1)
        for i, row in enumerate(rows):
            self.assertEqual(row[1], 0x1C000 + i * (0xFF000 // 512))

    def test_chunks_are_512_aligned(self):
        for _, _, size, _, _ in self.entries:
            self.assertEqual(size % 512, 0)
            self.assertLessEqual(size, 0xFF000)

    def test_verify_buffer_is_just_past_the_bundle(self):
        end = self.blobs[-1][0] + len(self.blobs[-1][1])
        self.assertEqual(self.verify_v, (end + 0xFFF) & ~0xFFF)

    def test_verify_buffer_does_not_overlap_staged_data(self):
        lo, hi = self.verify_v, self.verify_v + 0xFF000
        for src, chunk in self.blobs:
            self.assertFalse(src < hi and src + len(chunk) > lo,
                             f"overlap at {src:#x}")

    def test_old_hardcoded_verify_buffer_would_have_overlapped(self):
        old = 0xC6000000
        self.assertTrue(any(src <= old < src + len(chunk)
                            for src, chunk in self.blobs))
        new = self.verify_v
        self.assertFalse(any(src <= new < src + len(chunk)
                             for src, chunk in self.blobs))

    def test_entry_layout(self):
        for i, (a, sec, sz, lun, _label) in enumerate(self.entries):
            ea, esec, esz, elun = struct.unpack_from(
                "<QIII", self.tbl, 0x10 + i * 32)
            self.assertEqual((ea, esec, esz, elun), (a, sec, sz, lun))


if __name__ == "__main__":
    unittest.main()


class SplitMatchedTests(unittest.TestCase):
    def test_budget_rule_boundary(self):
        self.assertTrue(m._fits_budget(0x1AF0000))
        self.assertFalse(m._fits_budget(0x1B00000))

    def test_bundle_splits_into_two_requests(self):
        data = bytes(0x2500000)
        parts = m.split_matched(data)
        self.assertEqual(len(parts), 2)
        self.assertEqual(b"".join(parts), data)
        for part in parts:
            self.assertTrue(m._fits_budget(len(part)))
            self.assertEqual(len(part) % 0x1000, 0)

    def test_exact_request_stays_whole(self):
        data = bytes(0x1AF0000)
        self.assertEqual(m.split_matched(data), [data])

    def test_oversize_is_reduced_to_fit(self):
        data = bytes(0x1B00000 + 0x1000)
        parts = m.split_matched(data)
        self.assertGreater(len(parts), 1)
        self.assertEqual(b"".join(parts), data)
        for part in parts:
            self.assertTrue(m._fits_budget(len(part)))
