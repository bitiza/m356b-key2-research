#!/usr/bin/env python3
"""Generate payload_fuse.S/binary from port/keys/hmac.bin.

The KEY2 fuse is IRREVERSIBLE.  This script only builds the payload; it never
touches hardware.
"""
import zlib

key = open("port/keys/hmac.bin", "rb").read()
assert len(key) == 32
crc = zlib.crc32(key) & 0xFFFFFFFF
print(f"key   {key.hex()}")
print(f"crc32 {crc:#010x}")

bytes_src = ", ".join(f"0x{b:02x}" for b in key)
src = f""".text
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
	movk	x9, #0xe000, lsl 16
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
	movk	x9, #0xe000, lsl 16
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
open("payload_fuse.S", "w").write(src)
print("wrote payload_fuse.S")
