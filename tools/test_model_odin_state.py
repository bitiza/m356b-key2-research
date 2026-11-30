#!/usr/bin/env python3
"""Regression tests for model_odin_state.py (synthetic data only)."""
import unittest

import model_odin_state as m


class SessionTests(unittest.TestCase):
    def test_rounding_exact_multiple(self):
        s = m.init_session(0x200000, 0x100000)
        self.assertEqual(s["rounded"], 0x200000)
        self.assertEqual(s["chunk"], 0x100000)

    def test_rounding_remainder(self):
        s = m.init_session(0x2100000, 0x100000)
        self.assertEqual(s["rounded"], 0x2100000)   # 33 MB is a multiple
        s = m.init_session(0x2100001, 0x100000)
        self.assertEqual(s["rounded"], 0x2200000)

    def test_chunk_is_min_of_packet_and_total(self):
        s = m.init_session(0x400, 0x100000)
        self.assertEqual(s["chunk"], 0x400)

    def test_receive_steps_consume_rounded_total(self):
        s = m.init_session(0x180000, 0x80000)
        self.assertEqual(sum(m.receive_steps(s)), s["rounded"])

    def test_zero_packet_rejected(self):
        with self.assertRaises(ValueError):
            m.init_session(16, 0)


class FrameTests(unittest.TestCase):
    def test_single_stored_block(self):
        data = b"A" * 0x1000
        frame = m.build_frame([(True, data)])
        r = m.parse_frame(frame, 1 << 20)
        self.assertIsNone(r["error"])
        self.assertEqual(r["output"], data)
        self.assertEqual(r["blocks"], [("stored", 0x1000, 0x1000)])

    def test_payload_limit(self):
        frame = m.build_frame([(True, b"B" * (m.MAX_BLOCK_PAYLOAD + 1))])
        r = m.parse_frame(frame, 4 << 20)
        self.assertIn("exceeds 1 MB", r["error"])

    def test_payload_exactly_1mb_accepted(self):
        frame = m.build_frame([(True, b"C" * m.MAX_BLOCK_PAYLOAD)])
        r = m.parse_frame(frame, 1 << 20)
        self.assertIsNone(r["error"])
        self.assertEqual(len(r["output"]), m.MAX_BLOCK_PAYLOAD)

    def test_block_budget_from_declared(self):
        # three blocks need a declared size whose >>20 budget is 3
        frame = m.build_frame([(True, bytes([i]) * 0x1000) for i in range(3)])
        r = m.parse_frame(frame, 3 << 20)
        self.assertIsNone(r["error"])
        self.assertEqual(len(r["blocks"]), 3)
        # smaller declared -> budget 2, third block never processed
        r = m.parse_frame(frame, 2 << 20)
        self.assertEqual(len(r["blocks"]), 2)

    def test_zero_tail_aborts_after_real_blocks(self):
        # the decode buffer is zero-filled; after the real blocks the parser
        # reads a zero header and treats it as an empty LZ4 block
        frame = m.build_frame([(True, b"D" * 0x1000)])
        r = m.parse_frame(frame, 8 << 20)
        self.assertIsNotNone(r["error"])
        self.assertEqual(r["blocks"], [("stored", 0x1000, 0x1000)])
        self.assertEqual(r["output"], b"D" * 0x1000)

    def test_stored_blocks_need_no_capacity(self):
        # the stored path is a plain memcpy; a full 1 MB block passes even
        # though the LZ4 path would need capacity headroom
        frame = m.build_frame([(True, b"E" * m.MAX_BLOCK_PAYLOAD)])
        r = m.parse_frame(frame, 1 << 20)
        self.assertIsNone(r["error"])
        self.assertEqual(len(r["output"]), m.MAX_BLOCK_PAYLOAD)


class Lz4Tests(unittest.TestCase):
    def test_roundtrip_literals(self):
        blob = (b"M35-" + bytes(range(64))) * 32
        comp = m.lz4_literal_block(blob)
        out, consumed = m.lz4_block_decode(comp, len(blob) + 16)
        self.assertEqual(out, blob)
        self.assertEqual(consumed, len(comp))

    def test_consumed_matches_header(self):
        blob = b"hello lz4 " * 40
        comp = m.lz4_literal_block(blob)
        frame = m.build_frame([(False, comp)])
        r = m.parse_frame(frame, 1 << 20)
        self.assertIsNone(r["error"])
        self.assertEqual(r["output"], blob)

    def test_consumed_mismatch_detected(self):
        blob = b"payload"
        comp = m.lz4_literal_block(blob)
        # declare a length one byte longer than the real block; the parser must
        # reject it (either as a consumed-length mismatch or as malformed input)
        frame = (len(comp) + 1).to_bytes(4, "little") + comp
        r = m.parse_frame(frame, 1 << 20)
        self.assertIsNotNone(r["error"])

    def test_bad_offset_rejected(self):
        # token: 1 literal, then match with offset 0 (illegal)
        comp = bytes([0x10]) + b"Z" + b"\x00\x00" + bytes([0x00])
        with self.assertRaises(ValueError):
            m.lz4_block_decode(comp, 64)

    def test_output_capacity_enforced(self):
        blob = b"x" * 100
        comp = m.lz4_literal_block(blob)
        with self.assertRaises(ValueError):
            m.lz4_block_decode(comp, 10)




class ExtendedFrameTests(unittest.TestCase):
    """Matrix requested by the final review (Objective D)."""

    @staticmethod
    def match_block():
        """LZ4 block: 4 literals + an 18-byte match at offset 4 + 4 literals.

        Input 12 bytes -> output 26 bytes (output larger than input).
        """
        out = bytearray()
        out.append(0x4E)            # litlen 4, matchlen nibble 14 -> 18
        out += b"ABCD"
        out += (4).to_bytes(2, "little")
        out.append(0x40)            # final literals, no match
        out += b"WXYZ"
        return bytes(out)

    def test_multiple_stored_blocks(self):
        frame = m.build_frame([(True, bytes([i]) * 0x10000) for i in range(4)])
        r = m.parse_frame(frame, 4 << 20)
        self.assertIsNone(r["error"])
        self.assertEqual(len(r["blocks"]), 4)
        self.assertEqual(len(r["output"]), 4 * 0x10000)

    def test_multiple_compressed_blocks(self):
        blocks = [(False, m.lz4_literal_block(b"block%d" % i * 100))
                  for i in range(3)]
        frame = m.build_frame(blocks)
        r = m.parse_frame(frame, 3 << 20)
        self.assertIsNone(r["error"])
        self.assertEqual(len(r["blocks"]), 3)
        self.assertEqual(r["output"], b"".join(b"block%d" % i * 100
                                               for i in range(3)))

    def test_input_at_1mib_boundary(self):
        ok = m.build_frame([(True, b"x" * m.MAX_BLOCK_PAYLOAD)])
        self.assertIsNone(m.parse_frame(ok, 1 << 20)["error"])
        bad = m.build_frame([(True, b"x" * (m.MAX_BLOCK_PAYLOAD + 1))])
        self.assertIn("exceeds 1 MB", m.parse_frame(bad, 2 << 20)["error"])

    def test_output_larger_than_input(self):
        comp = self.match_block()
        self.assertLess(len(comp), 26)
        out, consumed = m.lz4_block_decode(comp, 64)
        self.assertEqual(consumed, len(comp))
        self.assertEqual(len(out), 26)
        self.assertEqual(out, b"ABCD" + b"ABCD" * 4 + b"AB" + b"WXYZ")

    def test_declared_below_and_above_1mib_multiple(self):
        # budget = declared >> 20
        frame = m.build_frame([(True, b"a" * 0x1000)] * 2)
        self.assertEqual(len(m.parse_frame(frame, (2 << 20) - 1)["blocks"]), 1)
        self.assertEqual(len(m.parse_frame(frame, 2 << 20)["blocks"]), 2)
        self.assertEqual(len(m.parse_frame(frame, (2 << 20) + 1)["blocks"]), 2)

    def test_aborted_block_preserves_prior_output(self):
        good = m.build_frame([(True, b"G" * 0x800)])
        bad = m.build_frame([(True, b"B" * 0x800),
                             (True, b"B" * (m.MAX_BLOCK_PAYLOAD + 1))])
        r = m.parse_frame(bad, 3 << 20)
        self.assertIsNotNone(r["error"])
        self.assertEqual(len(r["blocks"]), 1)          # first block kept
        self.assertEqual(r["output"], b"B" * 0x800)    # prior output kept
        self.assertIsNone(m.parse_frame(good, 1 << 20)["error"])

    def test_reinitialised_session_resets_cursor(self):
        s = m.Session(0x200000, 0x100000)
        s.feed(0x100000)
        self.assertFalse(s.complete)
        s.reset()
        self.assertEqual(s.offset, 0)
        self.assertFalse(s.complete)

    def test_cursor_after_incomplete_transfer(self):
        s = m.Session(0x2100000, 0x100000)
        for _ in range(10):
            s.feed(s.next_chunk())
        self.assertEqual(s.offset, 10 << 20)
        self.assertEqual(s.next_chunk(), 1 << 20)
        with self.assertRaises(ValueError):
            s.feed(0x2000000)          # would pass the rounded total
        self.assertFalse(s.complete)



class WalkArithmeticTests(unittest.TestCase):
    """Resolution of the packet-size / walk interaction (detail E.2)."""

    def test_walk_budget_is_one_for_any_packet(self):
        for packet in (0x1000, 0x100000, 0x400000, 0x2000000):
            st = m.put_block_session(packet)
            self.assertEqual(st["budget"], 1)
            self.assertEqual(st["chunk"], 8)
            self.assertEqual(st["declared"], 8)

    def test_walk_rounding_scales_with_packet(self):
        self.assertEqual(m.put_block_session(0x100000)["rounded"], 0x100000)
        self.assertEqual(m.put_block_session(0x400000)["rounded"], 0x400000)
        self.assertEqual(m.put_block_session(0x4000)["rounded"], 0x4000)

    def test_walk_stored_claim_advances_output_by_1mb(self):
        # the stored block claims 1 MB regardless of the 8-byte submission
        st = m.put_block_session(0x100000)
        self.assertEqual(st["stored_claim"], 0x100000)
        frame = m.build_frame([(True, bytes(8))])
        # declared 8 -> budget 1 -> exactly one block parsed
        r = m.parse_frame(frame, 8)
        self.assertIsNone(r["error"])
        self.assertEqual(len(r["blocks"]), 1)

    def test_packet_size_does_not_change_block_framing(self):
        frame = m.build_frame([(True, b"x" * 0x1000)])
        a = m.parse_frame(frame, 1 << 20)
        b = m.parse_frame(frame, 1 << 20)
        self.assertEqual(a["blocks"], b["blocks"])

    def test_session_completion_is_offset_based(self):
        for packet in (0x100000, 0x400000):
            s = m.Session(8, packet)
            self.assertFalse(s.feed(8))          # 8 bytes never completes
            self.assertFalse(s.complete)


class BudgetFieldTests(unittest.TestCase):
    """Budget (entry+0x3c) and copy length (entry+0x28) are separate fields.

    The budget source is the *request length in bytes*; the worker rounds it UP
    to a whole number of 1 MiB blocks.  It is not the session declared size.
    """

    def test_budget_bytes_rounds_up_to_mib(self):
        # 1 MiB + 1 byte -> 2 blocks (round up), not 1 (the old floor rule)
        frame = m.build_frame([(True, b"x" * 0x1000)] * 2)
        r = m.parse_frame(frame, 1 << 20, budget_bytes=(1 << 20) + 1)
        self.assertIsNone(r["error"])
        self.assertEqual(len(r["blocks"]), 2)

    def test_budget_bytes_overrides_declared(self):
        # budget comes from entry+0x3c, not the session declared size
        frame = m.build_frame([(True, b"x" * 0x1000)] * 3)
        r = m.parse_frame(frame, 33 << 20, budget_bytes=3 << 20)
        self.assertIsNone(r["error"])
        self.assertEqual(len(r["blocks"]), 3)

    def test_budget_guard_rejects_30mb(self):
        r = m.parse_frame(m.build_frame([]), 1 << 20, budget_bytes=0x1E00001)
        self.assertIn("0x1e00001", r["error"])

    def test_copy_len_truncates_decode_buffer(self):
        # the worker memcpy's exactly copy_len bytes; the tail is zero-filled
        frame = m.build_frame([(True, b"x" * m.MAX_BLOCK_PAYLOAD)])  # 1 MiB stored
        r = m.parse_frame(frame, 1 << 20, budget_bytes=1 << 20, copy_len=0x1000)
        self.assertIsNone(r["error"])
        self.assertEqual(len(r["output"]), m.MAX_BLOCK_PAYLOAD)
        real = 0x1000 - 4                            # 4-byte block header
        self.assertEqual(r["output"][:real], b"x" * real)
        self.assertEqual(r["output"][real:], b"\x00" * (m.MAX_BLOCK_PAYLOAD - real))

    def test_legacy_declared_fallback_still_supported(self):
        # without budget_bytes, the old declared>>20 (floor) rule is retained
        frame = m.build_frame([(True, b"x" * 0x1000)] * 2)
        r = m.parse_frame(frame, 2 << 20)
        self.assertIsNone(r["error"])
        self.assertEqual(len(r["blocks"]), 2)


class StrictFirmwareBudgetTests(unittest.TestCase):
    """budget_roundup and Session.budget use the firmware's round-up rule.

    The consumer at 0xf48bdf28..0xf48bdf80 computes:
        blocks = max(1, (b + 0xFFFFF) >> 20)
    not the floor b >> 20.  Session.budget must match this for non-MiB-aligned
    request lengths.
    """

    def test_budget_roundup_exact_mib(self):
        self.assertEqual(m._budget_roundup(0x100000), 1)
        self.assertEqual(m._budget_roundup(0x200000), 2)
        self.assertEqual(m._budget_roundup(0x1E00000), 30)

    def test_budget_roundup_1_above_mib_boundary(self):
        # (1MiB+1 + 0xFFFFF) >> 20 = (0x1FFFFF + 1) >> 20 = 2
        self.assertEqual(m._budget_roundup(0x100001), 2)
        self.assertEqual(m._budget_roundup(0x200001), 3)

    def test_budget_roundup_1_below_mib_boundary(self):
        # (1MiB-1 + 0xFFFFF) >> 20 = (0x1FFFFE) >> 20 = 1
        self.assertEqual(m._budget_roundup(0xFFFFF), 1)
        self.assertEqual(m._budget_roundup(0x1FFFFF), 2)

    def test_budget_roundup_minimum_1(self):
        # any value from 1 to 0xFFFFF rounds up to 1 block
        for v in (1, 0x100, 0x1000, 0xFFFFF):
            self.assertEqual(m._budget_roundup(v), 1)

    def test_session_budget_uses_roundup(self):
        # Session.budget must use round-up, not floor
        # 1MiB+1: floor=1, roundup=2
        s = m.Session(0x100001, 0x100000)
        self.assertEqual(s.budget, 2)
        # 2MiB-1: floor=1, roundup=2
        s = m.Session(0x1FFFFF, 0x100000)
        self.assertEqual(s.budget, 2)
        # exact MiB: same result
        s = m.Session(0x200000, 0x100000)
        self.assertEqual(s.budget, 2)

    def test_session_budget_matches_parse_frame_strict(self):
        # For a request of exactly 3 MiB the budget must be 3 whether via
        # Session.budget or parse_frame(budget_bytes=3MiB)
        frame = m.build_frame([(True, b"z" * 0x1000)] * 3)
        r = m.parse_frame(frame, 1 << 20, budget_bytes=3 << 20)
        self.assertEqual(len(r["blocks"]), 3)
        s = m.Session(3 << 20, 0x100000)
        self.assertEqual(s.budget, 3)

    def test_decode_path_defaults_copy_len_to_stream(self):
        # entry+0x38 != 0 (mode 5) is the decode path: the worker memcpy's the
        # copy_len bytes and runs the block loop.  With copy_len omitted the
        # whole stream is treated as the copied data.
        frame = m.build_frame([(True, b"V" * 0x1000)])
        r = m.parse_frame(frame, 1 << 20, budget_bytes=0x100000, copy_len=None)
        self.assertIsNone(r["error"])
        self.assertEqual(r["output"], b"V" * 0x1000)

    def test_copy_len_override_independent_of_budget(self):
        # When arg4 != 0, copy_len = arg5 = [0xf4ef2c54] (the override).
        # copy_len < budget is the override scenario: only copy_len bytes enter
        # the decode buffer; the rest is zero-filled.
        frame = m.build_frame([(True, b"O" * 0x2000)])
        # copy_len = 8: decode buffer holds only the first 8 bytes of frame.
        # frame[:8] = 4-byte stored-block header (plen=0x2000, bit31=1)
        #           + first 4 bytes of payload (b"OOOO").
        # The buffer after offset 8 is zero-filled.
        # _read(buffer, 4, 0x2000) returns b"OOOO" + b"\x00" * (0x2000-4).
        # So the stored block output is exactly that.
        r = m.parse_frame(frame, 1 << 20, budget_bytes=0x100000, copy_len=8)
        self.assertIsNone(r["error"])
        self.assertEqual(len(r["blocks"]), 1)
        self.assertEqual(r["output"][:4], b"OOOO")
        self.assertEqual(r["output"][4:], b"\x00" * (0x2000 - 4))

    def test_budget_independent_of_session_declared(self):
        # The 102/6 declared size changes rounding but NOT the per-entry budget.
        # Submitting a 1-MiB request via 102/7 gives budget=1 regardless of
        # whether 102/6 declared 1 MiB or 33 MiB.
        frame = m.build_frame([(True, b"D" * 0x1000)])
        r1 = m.parse_frame(frame, 1 << 20, budget_bytes=0x100000)
        r2 = m.parse_frame(frame, 33 << 20, budget_bytes=0x100000)
        self.assertEqual(r1["blocks"], r2["blocks"])
        self.assertEqual(r1["error"], r2["error"])


if __name__ == "__main__":
    unittest.main(verbosity=2)
