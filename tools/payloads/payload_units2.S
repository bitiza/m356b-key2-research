// Read-only probe #2: resolve the count unit.
// Fill 0xc5600000 with 0xAA, then blk_bread at offset 0xfd0000 with count=1.
// If count is bytes  -> only 1 byte changes (0x47 expected if offset is bytes)
// If count is blocks -> 512 bytes change
// Report: status, first 4 bytes, byte at +8, and a changed-byte count.
.text
.globl _start
_start:
	movz	x9, #0x0000
	movk	x9, #0xe100, lsl #16
	mov	w8, #0x10ad
	str	w8, [x9]

	// fill 0x1000 bytes at 0xc5600000 with 0xaa
	movz	x10, #0x0000
	movk	x10, #0xc560, lsl #16
	mov	w11, #0xaa
	mov	w12, #0x1000
1:	strb	w11, [x10], #1
	subs	w12, w12, #1
	b.ne	1b

	// blk_bread(0xc5600000, 0, 0xfd0000, 1)
	movz	x0, #0x0000
	movk	x0, #0xc560, lsl #16
	mov	w1, #0
	movz	w2, #0x0000
	movk	w2, #0xfd, lsl #16
	mov	w3, #1
	movz	x16, #0x72f4
	movk	x16, #0xf484, lsl #16
	blr	x16

	movz	x9, #0x0000
	movk	x9, #0xe100, lsl #16
	str	w0, [x9, #0x10]

	movz	x10, #0x0000
	movk	x10, #0xc560, lsl #16
	ldr	x11, [x10]
	str	x11, [x9, #0x18]

	// count how many of the first 0x1000 bytes are no longer 0xaa
	mov	x12, #0
	mov	x13, #0
	mov	w14, #0x1000
2:	ldrb	w15, [x10, x13]
	cmp	w15, #0xaa
	cset	w16, ne
	add	x12, x12, x16
	add	x13, x13, #1
	cmp	w13, w14
	b.lo	2b
	str	w12, [x9, #0x20]

	movz	w8, #0x3c00
	movk	w8, #0x1186, lsl #16
	ldr	w9, [x8]
	orr	w9, w9, #2
	str	w9, [x8]
3:	b	3b
