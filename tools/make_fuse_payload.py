#!/usr/bin/env python3
"""Generate payload_fuse.S from a local 32-byte KEY2 HMAC key file.

The KEY2 fuse is IRREVERSIBLE.  This script only builds the assembly source;
it never touches hardware and never prints key material to stdout/stderr.
"""
import argparse
import os
import sys
import zlib
from pathlib import Path

DEFAULT_KEY_PATH = "port/keys/hmac.bin"
DEFAULT_OUT_PATH = "payload_fuse.S"
KEY_SIZE_BYTES = 32


def load_key(path: str | Path) -> bytes:
    """Read and validate a 32-byte KEY2 HMAC key from disk."""
    key_path = Path(path)
    key = key_path.read_bytes()
    if len(key) != KEY_SIZE_BYTES:
        raise ValueError(
            f"expected {KEY_SIZE_BYTES}-byte key in {key_path}, got {len(key)} bytes"
        )
    return key


def render_fuse_assembly(key: bytes) -> str:
    """Render the AArch64 KEY2 fuse payload assembly for a 32-byte key."""
    if len(key) != KEY_SIZE_BYTES:
        raise ValueError(f"expected {KEY_SIZE_BYTES}-byte key, got {len(key)} bytes")

    crc = zlib.crc32(key) & 0xFFFFFFFF
    bytes_src = ", ".join(f"0x{b:02x}" for b in key)
    return f""".text
.globl _start
_start:
	// zero otp_data at 0xe0002000 (192 bytes)
	movz	x9, #0x0000
	movk	x9, #0xe000, lsl #16
	add	x9, x9, #0x2000
	mov	x10, #0
	mov	w11, #192
1:	strb	w10, [x9], #1
	subs	w11, w11, #1
	b.ne	1b

	// copy the 32-byte KEY2
	movz	x9, #0x0000
	movk	x9, #0xe000, lsl #16
	add	x9, x9, #0x2000
	adr	x12, key
	mov	w11, #32
2:	ldrb	w10, [x12], #1
	strb	w10, [x9], #1
	subs	w11, w11, #1
	b.ne	2b

	// key_len = 32, checksum = crc32(key)
	sub	x9, x9, #32
	mov	w10, #32
	str	w10, [x9, #128]
	movz	w10, #{crc & 0xffff}
	movk	w10, #{(crc >> 16) & 0xffff}, lsl 16
	str	w10, [x9, #132]

	// clean the 192-byte structure to the point of coherency
	movz	x13, #0x0000
	movk	x13, #0xe000, lsl #16
	add	x13, x13, #0x2000
	mov	w14, #3
3:	dc	civac, x13
	add	x13, x13, #64
	subs	w14, w14, #1
	b.ne	3b
	dsb	sy
	isb

	// SMC(0xC2001014, 0x16, &otp_data)
	movz	x0, #0x1014
	movk	x0, #0xc200, lsl 16
	mov	x1, #0x16
	movz	x2, #0x0000
	movk	x2, #0xe000, lsl 16
	add	x2, x2, #0x2000
	mov	x3, #0
	smc	#0
	movz	x9, #0x0000
	movk	x9, #0xe000, lsl #16
	str	w0, [x9, #0x2100]
	cbnz	w0, skip

	// SMC(0xC2001014, 0x17, 0) - use the new key
	movz	x0, #0x1014
	movk	x0, #0xc200, lsl 16
	mov	x1, #0x17
	mov	x2, #0
	mov	x3, #0
	smc	#0
	movz	x9, #0x0000
	movk	x9, #0xe000, lsl #16
	str	w0, [x9, #0x2104]

skip:
	movz	w10, #0x3c00
	movk	w10, #0x1186, lsl 16
	ldr	w11, [x10]
	orr	w11, w11, #2
	str	w11, [x10]
4:	b	4b

	.balign 8
key:
	.byte {bytes_src}
"""


def write_secure_file(path: str | Path, content: str, mode: int = 0o600) -> Path:
    """Write text to path with restrictive owner-only permissions (0600)."""
    out_path = Path(path)
    out_path.parent.mkdir(parents=True, exist_ok=True)
    fd = os.open(out_path, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, mode)
    try:
        with os.fdopen(fd, "w", encoding="utf-8") as fh:
            fh.write(content)
    except Exception:
        raise
    os.chmod(out_path, mode)
    return out_path


def parse_args(argv: list[str] | None = None) -> argparse.Namespace:
    ap = argparse.ArgumentParser(
        description="Generate payload_fuse.S from a local 32-byte KEY2 HMAC key."
    )
    ap.add_argument(
        "--key",
        default=os.environ.get("KEY2_HMAC_PATH", DEFAULT_KEY_PATH),
        help=f"path to 32-byte KEY2 HMAC binary (default: {DEFAULT_KEY_PATH} or $KEY2_HMAC_PATH)",
    )
    ap.add_argument(
        "--out",
        default=DEFAULT_OUT_PATH,
        help=f"output assembly file path (default: {DEFAULT_OUT_PATH})",
    )
    return ap.parse_args(argv)


def main(argv: list[str] | None = None) -> int:
    args = parse_args(argv)
    try:
        key = load_key(args.key)
    except (OSError, ValueError) as exc:
        print(f"error: {exc}", file=sys.stderr)
        return 1

    crc = zlib.crc32(key) & 0xFFFFFFFF
    src = render_fuse_assembly(key)
    out_path = write_secure_file(args.out, src, mode=0o600)
    print(f"crc32 {crc:#010x}")
    print(f"wrote {out_path} (mode 0600)")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
