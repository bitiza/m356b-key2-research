#!/usr/bin/env python3
"""Synthetic regression tests for make_fuse_payload.py (no real keys or hardware)."""
import contextlib
import io
import os
import stat
import tempfile
import unittest
import zlib
from pathlib import Path

import make_fuse_payload as mfp


SYNTHETIC_KEY = bytes(range(0x10, 0x30))


class MakeFusePayloadTests(unittest.TestCase):
    def test_load_key_valid(self):
        with tempfile.TemporaryDirectory() as tmp:
            key_path = Path(tmp) / "hmac.bin"
            key_path.write_bytes(SYNTHETIC_KEY)
            self.assertEqual(mfp.load_key(key_path), SYNTHETIC_KEY)

    def test_load_key_rejects_wrong_length(self):
        with tempfile.TemporaryDirectory() as tmp:
            for bad_len in (0, 16, 31, 33, 64):
                key_path = Path(tmp) / f"bad_{bad_len}.bin"
                key_path.write_bytes(b"\x55" * bad_len)
                with self.assertRaises(ValueError):
                    mfp.load_key(key_path)

    def test_render_fuse_assembly_embeds_crc_and_smcs(self):
        src = mfp.render_fuse_assembly(SYNTHETIC_KEY)
        crc = zlib.crc32(SYNTHETIC_KEY) & 0xFFFFFFFF
        self.assertIn(f"movz\tw10, #{crc & 0xffff}", src)
        self.assertIn(f"movk\tw10, #{(crc >> 16) & 0xffff}, lsl 16", src)
        self.assertIn("mov\tx1, #0x16", src)
        self.assertIn("mov\tx1, #0x17", src)
        self.assertIn("movk\tx0, #0xc200, lsl 16", src)
        expected_bytes = ", ".join(f"0x{b:02x}" for b in SYNTHETIC_KEY)
        self.assertIn(f".byte {expected_bytes}", src)

    def test_cli_writes_mode_0600_and_never_prints_key(self):
        with tempfile.TemporaryDirectory() as tmp:
            key_path = Path(tmp) / "synthetic_hmac.bin"
            out_path = Path(tmp) / "payload_fuse.S"
            key_path.write_bytes(SYNTHETIC_KEY)
            # Pre-create with permissive mode to verify chmod tightens it.
            out_path.write_text("stale", encoding="utf-8")
            os.chmod(out_path, 0o644)

            stdout = io.StringIO()
            stderr = io.StringIO()
            with contextlib.redirect_stdout(stdout), contextlib.redirect_stderr(stderr):
                rc = mfp.main(["--key", str(key_path), "--out", str(out_path)])

            self.assertEqual(rc, 0)
            self.assertEqual(stderr.getvalue(), "")
            out_text = stdout.getvalue()
            self.assertNotIn(SYNTHETIC_KEY.hex(), out_text)
            crc = zlib.crc32(SYNTHETIC_KEY) & 0xFFFFFFFF
            self.assertIn(f"crc32 {crc:#010x}", out_text)

            mode = stat.S_IMODE(out_path.stat().st_mode)
            self.assertEqual(mode, 0o600)
            self.assertIn(".globl _start", out_path.read_text(encoding="utf-8"))

    def test_cli_missing_key_returns_nonzero(self):
        with tempfile.TemporaryDirectory() as tmp:
            missing = Path(tmp) / "does_not_exist.bin"
            out_path = Path(tmp) / "payload_fuse.S"
            stdout = io.StringIO()
            stderr = io.StringIO()
            with contextlib.redirect_stdout(stdout), contextlib.redirect_stderr(stderr):
                rc = mfp.main(["--key", str(missing), "--out", str(out_path)])
            self.assertEqual(rc, 1)
            self.assertIn("error:", stderr.getvalue())
            self.assertFalse(out_path.exists())


if __name__ == "__main__":
    unittest.main()
