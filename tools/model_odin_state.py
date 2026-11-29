#!/usr/bin/env python3
"""Executable model of the M35 (s5e8835) V3 compressed-download pipeline.

Rewritten after locating the real decompressor (see
M35_DECOMPRESSOR_IDENTIFICATION.md and M35_V3_DECOMPRESSION_CALLGRAPH.md).

What changed vs model_odin_state_v1.py (kept for the record):

  * v1 assumed a single "stored block" per session and had no codec model.
  * v1 had no notion of the 1 MB per-block limit.
  * v1 had no block budget (declared_len >> 20).
  * v1's narrative claimed the decompressed output was bounded by the session
    total; the disassembly shows the output capacity is passed separately (1 MB
    or a page remainder), so that claim is dropped.

The model now implements:

  receive session  (0xf4863a20 / 0xf4863a88)
  frame parser     (0xf48bddf0-ish loop inside 0xf48bde48)
  LZ4 block decode (0xf493511c), with the consumed-input return value

It is a model of the recovered contract, not a CPU emulator.
"""

HEADER_STORED = 1 << 31
MAX_BLOCK_PAYLOAD = 0x100000        # cmp w27,#0x100000 ; b.hi error
MINMATCH = 4


# --------------------------------------------------------------------------
# session state (0xf4863a20 state initialiser, 0xf4863a88 receive worker)
# --------------------------------------------------------------------------
def init_session(declared, packet):
    if packet <= 0:
        raise ValueError("packet size must be positive")
    q, r = divmod(declared, packet)
    rounded = declared if r == 0 else (q + 1) * packet
    return {
        "declared": declared,
        "offset": 0,
        "rounded": rounded,
        "chunk": min(packet, declared),
        "flag": 1,
    }


def receive_steps(session):
    """Yield the USB chunk sizes the worker will accept until completion."""
    left = session["rounded"]
    while left:
        n = min(session["chunk"], left)
        left -= n
        yield n


# --------------------------------------------------------------------------
# LZ4 block decode (0xf493511c) - returns (out_bytes, consumed)
# --------------------------------------------------------------------------
def lz4_block_decode(src, out_capacity):
    """Minimal LZ4 block decoder mirroring LZ4_decompress_generic.

    Returns (decompressed_bytes, consumed_input_bytes).  Raises ValueError on
    malformed input or output overflow, which the firmware reports as -1.
    """
    i = 0
    out = bytearray()
    n = len(src)
    while True:
        if i >= n:
            raise ValueError("truncated token")
        token = src[i]
        i += 1
        litlen = token >> 4
        if litlen == 15:
            while True:
                if i >= n:
                    raise ValueError("truncated literal length")
                b = src[i]
                i += 1
                litlen += b
                if b != 255:
                    break
        if i + litlen > n:
            raise ValueError("literal overrun")
        if len(out) + litlen > out_capacity:
            raise ValueError("output overflow (literals)")
        out += src[i:i + litlen]
        i += litlen
        if i == n:
            break                      # last sequence has no match
        if i + 2 > n:
            raise ValueError("truncated offset")
        offset = src[i] | (src[i + 1] << 8)
        i += 2
        if offset == 0 or offset > len(out):
            raise ValueError("bad match offset")
        matchlen = token & 0xF
        if matchlen == 15:
            while True:
                if i >= n:
                    raise ValueError("truncated match length")
                b = src[i]
                i += 1
                matchlen += b
                if b != 255:
                    break
        matchlen += MINMATCH
        if len(out) + matchlen > out_capacity:
            raise ValueError("output overflow (match)")
        start = len(out) - offset
        for k in range(matchlen):
            out.append(out[start + k])
    return bytes(out), i


def lz4_literal_block(data):
    """Produce a valid LZ4 block that is literals only (helper for tests)."""
    out = bytearray()
    litlen = len(data)
    token = (15 if litlen >= 15 else litlen) << 4
    out.append(token)
    if litlen >= 15:
        rest = litlen - 15
        while rest >= 255:
            out.append(255)
            rest -= 255
        out.append(rest)
    out += data
    return bytes(out)


# --------------------------------------------------------------------------
# frame parser (block loop inside 0xf48bde48)
# --------------------------------------------------------------------------
def _read(stream, off, n):
    """Reads past the end return zeros (the decode buffer is zero-filled)."""
    chunk = stream[off:off + n]
    if len(chunk) < n:
        chunk = chunk + bytes(n - len(chunk))
    return chunk


def parse_frame(stream, declared, block_capacity=MAX_BLOCK_PAYLOAD, budget_blocks=None):
    """Replay the worker's block loop over `stream`.

    The firmware buffer is zero-filled, so reads past the supplied stream see
    zeros.  The output capacity passed to LZ4 is per block (1 MB, or a page
    remainder), not cumulative - so it is modelled per call.

    Returns dict(blocks, output, error, consumed).
    """
    # The worker takes the block budget from a *separate* field of the ring
    # entry (entry+0x3c, 0xf48bef24) than the copy length (entry+0x20/0x28,
    # 0xf48bef50).  Callers that only know the declared size can pass
    # budget_blocks to model an explicit budget.
    budget = budget_blocks if budget_blocks is not None else max(1, declared >> 20)
    off = 0
    blocks = []
    out = bytearray()
    for _ in range(budget):
        hdr = int.from_bytes(_read(stream, off, 4), "little")
        plen = hdr & 0x7FFFFFFF
        if plen > MAX_BLOCK_PAYLOAD:
            return {"blocks": blocks, "output": bytes(out),
                    "error": f"payload {plen:#x} exceeds 1 MB", "consumed": off}
        payload = _read(stream, off + 4, plen)
        if hdr & HEADER_STORED:
            out += payload                      # plain memcpy, no cap check
            blocks.append(("stored", plen, plen))
        else:
            try:
                decoded, consumed = lz4_block_decode(payload, block_capacity)
            except ValueError as exc:
                return {"blocks": blocks, "output": bytes(out),
                        "error": f"lz4: {exc}", "consumed": off}
            if consumed != plen:
                return {"blocks": blocks, "output": bytes(out),
                        "error": f"consumed {consumed} != header {plen}",
                        "consumed": off}
            out += decoded
            blocks.append(("lz4", plen, len(decoded)))
        off += plen + 4
    return {"blocks": blocks, "output": bytes(out), "error": None, "consumed": off}


def build_frame(blocks):
    """blocks: list of (stored: bool, payload bytes) -> stream."""
    out = bytearray()
    for stored, payload in blocks:
        hdr = len(payload) | (HEADER_STORED if stored else 0)
        out += hdr.to_bytes(4, "little")
        out += payload
    return bytes(out)


# --------------------------------------------------------------------------
# session cursor (host side of 102/6 .. 102/7)
# --------------------------------------------------------------------------
def put_block_session(packet, stored_claim=0x100000):
    """A walk step: declares 8 bytes but the stored-block header claims 1 MB.

    Returns the session arithmetic that the firmware would compute.
    """
    st = init_session(8, packet)
    st["budget"] = max(1, 8 >> 20)      # asr w8,w21,#0x14 ; csinc
    st["stored_claim"] = stored_claim
    st["declared"] = 8
    return st


class Session:
    """Host-side transfer arithmetic for one 102/6..102/7 sequence."""

    def __init__(self, declared, packet):
        self.packet = packet
        self.declared = declared
        self.rounded = init_session(declared, packet)["rounded"]
        self.chunk = min(packet, declared) if declared else 0
        self.offset = 0
        self.budget = max(1, declared >> 20)

    @property
    def complete(self):
        return self.offset >= self.rounded

    def next_chunk(self):
        """Size of the next USB chunk the worker will accept."""
        return min(self.chunk, self.rounded - self.offset)

    def feed(self, n):
        if n <= 0:
            raise ValueError("chunk must be positive")
        if self.offset + n > self.rounded:
            raise ValueError("chunk exceeds rounded total")
        self.offset += n
        return self.complete

    def reset(self):
        """Re-initialisation (0xf4863a20) resets all cursors."""
        self.offset = 0


def main():
    BIG = 0x2100000
    PACKET = 0x100000
    s = init_session(BIG, PACKET)
    steps = list(receive_steps(s))
    print(f"session: declared={BIG:#x} rounded={s['rounded']:#x} "
          f"chunk={s['chunk']:#x} steps={len(steps)}")
    print(f"block budget for {BIG:#x} = {max(1, BIG >> 20)}")

    print("\nsingle stored block (the working case):")
    st = build_frame([(True, b"A" * 0x80000)])
    r = parse_frame(st, BIG)
    print(f"  blocks={r['blocks']} error={r['error']} out={len(r['output']):#x}")

    print("\nthree stored blocks, declared matched to the block count:")
    st = build_frame([(True, bytes([0x40 + i]) * 0x80000) for i in range(3)])
    r = parse_frame(st, 3 << 20)
    print(f"  blocks={r['blocks']} error={r['error']} out={len(r['output']):#x}")

    print("\nsame three blocks but declared = 33 MB (budget 33):")
    r = parse_frame(st, BIG)
    print(f"  blocks={r['blocks']} error={r['error']}")

    print("\n1 MB + 1 byte payload (hard limit):")
    st = build_frame([(True, b"B" * (0x100000 + 1))])
    r = parse_frame(st, BIG)
    print(f"  error={r['error']}")

    print("\nLZ4-compressed block:")
    blob = (b"M35-LZ4-" + bytes(range(256))) * 64
    comp = lz4_literal_block(blob)
    st = build_frame([(False, comp)])
    r = parse_frame(st, 0x100000)
    print(f"  blocks={r['blocks']} error={r['error']} "
          f"roundtrip={r['output'] == blob}")


if __name__ == "__main__":
    main()
