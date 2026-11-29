// Read-only device-layout probe.
//  1. blk_bread(0xc5600000, 0, 0, 0x40000)  -> first 256 KB of the device
//  2. scan for PIT magic 0x12349876 -> record its byte offset
//  3. blk_bread(0xc5700000, 0, 1, 0x200)   -> resolve the offset unit by
//     comparing against A+1 (byte units) and A+0x200 (512B-sector units)
// Results at 0xe0000000:
//   +0x00 0x000010ad        entry marker
//   +0x04 status of the 256K read
//   +0x08 byte offset of PIT magic, or 0xffffffff
//   +0x0c status of the offset-1 read
//   +0x10 mismatches vs A+1        (0 = offset is in bytes)
//   +0x14 mismatches vs A+0x200    (0 = offset is in 512B sectors)
//   +0x18 first word of the offset-1 read
.text
.globl _start
_start:
	movz	x9, #0x0000
	movk	x9, #0xe000, lsl #16
	mov	w8, #0x10ad
	str	w8, [x9]

	// 256 KB read at offset 0
	movz	x0, #0x0000
	movk	x0, #0xc560, lsl #16
	mov	w1, #0
	mov	w2, #0
	movz	w3, #0x0000
	movk	w3, #0x4, lsl #16		// 0x40000
	movz	x16, #0x72f4
	movk	x16, #0xf484, lsl #16
	blr	x16
	movz	x9, #0x0000
	movk	x9, #0xe000, lsl #16
	str	w0, [x9, #4]

	// scan for 0x12349876
	movz	x10, #0x0000
	movk	x10, #0xc560, lsl #16
	mov	x12, x10
	movz	w13, #0x9876
	movk	w13, #0x1234, lsl #16
	movz	w11, #0x0000
	movk	w11, #0x4, lsl #16		// 0x40000 bytes
1:	ldr	w14, [x12], #4
	cmp	w14, w13
	b.eq	2f
	subs	w11, w11, #4
	b.ne	1b
	mov	w15, #-1
	b	3f
2:	sub	x15, x12, x10
	sub	x15, x15, #4
3:	str	w15, [x9, #8]

	// 0x200 read at offset 1
	movz	x0, #0x0000
	movk	x0, #0xc570, lsl #16
	mov	w1, #0
	mov	w2, #1
	mov	w3, #0x200
	movz	x16, #0x72f4
	movk	x16, #0xf484, lsl #16
	blr	x16
	movz	x9, #0x0000
	movk	x9, #0xe000, lsl #16
	str	w0, [x9, #0xc]

	// compare with A+1
	movz	x13, #0x0000
	movk	x13, #0xc570, lsl #16
	movz	x14, #0x0000
	movk	x14, #0xc560, lsl #16
	add	x14, x14, #1
	mov	x16, #0
	mov	x15, #0x200
4:	ldrb	w17, [x13], #1
	ldrb	w18, [x14], #1
	cmp	w17, w18
	cset	w19, ne
	add	x16, x16, x19
	subs	x15, x15, #1
	b.ne	4b
	str	w16, [x9, #0x10]

	// compare with A+0x200
	movz	x13, #0x0000
	movk	x13, #0xc570, lsl #16
	movz	x14, #0x0000
	movk	x14, #0xc560, lsl #16
	add	x14, x14, #0x200
	mov	x16, #0
	mov	x15, #0x200
5:	ldrb	w17, [x13], #1
	ldrb	w18, [x14], #1
	cmp	w17, w18
	cset	w19, ne
	add	x16, x16, x19
	subs	x15, x15, #1
	b.ne	5b
	str	w16, [x9, #0x14]

	movz	x10, #0x0000
	movk	x10, #0xc570, lsl #16
	ldr	w11, [x10]
	str	w11, [x9, #0x18]

	movz	w8, #0x3c00
	movk	w8, #0x1186, lsl #16
	ldr	w9, [x8]
	orr	w9, w9, #2
	str	w9, [x8]
6:	b	6b
