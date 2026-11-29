#!/usr/bin/env python3
"""Executable model of the Odin cmd-102 transfer state machine on s5e8835.

Reconstructed statically from LK (see KEY2_FUSE_ANALYSIS.md section 32):

  0xf4863a20  state init (cmd 102/6)   - divides by [0xf49e52d0]
  0xf4863a88  receive worker           - advances state.offset, checks rounded
  0xf4863dbc  completion               - memset(0xf4c9bee8, 0, 0x38)
  0xf4863090  per-chunk loop           - blk_bwrite then re-init
  0xf48bc7ec  cmd 100/5                - writes [0xf49e52d0] "packet data size"

The model reproduces the *observable* arithmetic (chunk plan, rounded totals,
receive offsets).  It is not a full CPU emulation - it models the state
variables the disassembly exposes.
"""

CHUNK_MIN_HEADER = 16 << 20          # worker takes a special path at >= 16 MB


def init_state(declared, packet):
    """0xf4863a20."""
    if packet == 0:
        raise ValueError("packet size 0")
    total = declared
    offset = 0
    q, r = divmod(declared, packet)
    rounded = declared if r == 0 else (q + 1) * packet
    chunk = min(packet, declared)
    return {
        "total": total,
        "offset": offset,
        "rounded": rounded,
        "flag": 1,
        "chunk": chunk,
        "header": chunk < CHUNK_MIN_HEADER,
    }


def receive(state, length):
    """0xf4863a88 - one USB chunk arrives."""
    state["offset"] += length
    return state["offset"] >= state["rounded"]   # True => completion path


def plan_chunks(declared, packet):
    """What the worker will ask for, chunk by chunk, until completion."""
    st = init_state(declared, packet)
    left = st["rounded"]
    sent = 0
    out = []
    while left:
        n = min(st["chunk"], left)
        out.append(n)
        left -= n
        sent += n
        if sent > (1 << 34):
            raise RuntimeError("runaway")
    return st, out


def main():
    BIG_BEGIN = 0x2100000            # 33 MB, our working declaration
    BIG_BLOCK = 0x100000             # 1 MB, our working packet size
    print("=== working combination: 33 MB declare, 1 MB packet ===")
    st, chunks = plan_chunks(BIG_BEGIN, BIG_BLOCK)
    print(f"  rounded={st['rounded']:#x} chunk={st['chunk']:#x} "
          f"chunks={len(chunks)} first={chunks[0]:#x}")

    print("\n=== 4 MB packet, 0x3ff000 payload (the stagebig/stagehigh case) ===")
    st, chunks = plan_chunks(0x3FF000, 0x400000)
    print(f"  rounded={st['rounded']:#x} chunk={st['chunk']:#x} "
          f"chunks={len(chunks)} first={chunks[0]:#x}")
    print("  -> the host sends ONE 0x3ff000 chunk; the worker still expects the")
    print("     rounded total, so the session never sees 'offset >= rounded'")
    print("     unless the host pads to 4 MB.")

    print("\n=== put_block: 8-byte session, 1 MB stored block ===")
    st = init_state(8, BIG_BLOCK)
    print(f"  declared=0x8 rounded={st['rounded']:#x} chunk={st['chunk']:#x}")
    print("  -> the session total (8) is much smaller than the 1 MB the stored")
    print("     block asks the decompressor to emit, so session size does NOT")
    print("     bound the decompressed output.  Any 'packet size breaks the")
    print("     walk' theory must explain the walk some other way.")

    print("\n=== multiple stored blocks in one stream ===")
    print("  one 102/6..102/7 pair = one decompressor session; the session ends")
    print("  at the first stored block's declared length, so trailing blocks are")
    print("  never entered -> staged DRAM stays zero (observed).")


if __name__ == "__main__":
    main()
