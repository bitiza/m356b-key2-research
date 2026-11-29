// Probe #3 (all reads, safe):
//  - count-unit test: fill buffer with 0xaa, read count=1, count changed bytes
//  - dump 0x200 bytes from: 0xfd0000 (UH start), 0x600000 (PARAM start),
//    0x61b800 (PARAM + save offset), 0 (device start)
// Layout at 0xe1000000:
//  +0x00 marker 0x10ad
//  +0x10 changed-byte count (count-unit test)
//  +0x14 first 4 bytes of that read
//  +0x18 count-unit status
//  +0x1c status of dump @0xfd0000
//  +0x20 status of dump @0x600000
//  +0x24 status of dump @0x61b800
//  +0x28 status of dump @0
//  +0x1000 0x200 @ 0xfd0000
//  +0x1200 0x200 @ 0x600000
//  +0x1400 0x200 @ 0x61b800
//  +0x1600 0x200 @ 0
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

	// count-unit test: blk_bread(0xc5600000, 0, 0xfd0000, 1)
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
	str	w0, [x9, #0x18]

	movz	x10, #0x0000
	movk	x10, #0xc560, lsl #16
	ldr	w11, [x10]
	str	w11, [x9, #0x14]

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
	str	w12, [x9, #0x10]

	// dump @0xfd0000 -> 0xc5620000
	movz	x0, #0x0000
	movk	x0, #0xc562, lsl #16
	mov	w1, #0
	movz	w2, #0x0000
	movk	w2, #0xfd, lsl #16
	mov	w3, #0x200
	movz	x16, #0x72f4
	movk	x16, #0xf484, lsl #16
	blr	x16
	movz	x9, #0x0000
	movk	x9, #0xe100, lsl #16
	str	w0, [x9, #0x1c]

	// dump @0x600000 -> 0xc5621000
	movz	x0, #0x0000
	movk	x0, #0xc562, lsl #16
	add	x0, x0, #0x1000
	mov	w1, #0
	movz	w2, #0x0000
	movk	w2, #0x60, lsl #16
	mov	w3, #0x200
	movz	x16, #0x72f4
	movk	x16, #0xf484, lsl #16
	blr	x16
	movz	x9, #0x0000
	movk	x9, #0xe100, lsl #16
	str	w0, [x9, #0x20]

	// dump @0x61b800 -> 0xc5622000
	movz	x0, #0x0000
	movk	x0, #0xc562, lsl #16
	add	x0, x0, #0x2000
	mov	w1, #0
	movz	w2, #0xb800
	movk	w2, #0x61, lsl #16
	mov	w3, #0x200
	movz	x16, #0x72f4
	movk	x16, #0xf484, lsl #16
	blr	x16
	movz	x9, #0x0000
	movk	x9, #0xe100, lsl #16
	str	w0, [x9, #0x24]

	// dump @0 -> 0xc5623000
	movz	x0, #0x0000
	movk	x0, #0xc562, lsl #16
	add	x0, x0, #0x3000
	mov	w1, #0
	mov	w2, #0
	mov	w3, #0x200
	movz	x16, #0x72f4
	movk	x16, #0xf484, lsl #16
	blr	x16
	movz	x9, #0x0000
	movk	x9, #0xe100, lsl #16
	str	w0, [x9, #0x28]

	// copy the four 0x200 dumps to 0xe1001000/1200/1400/1600
	movz	x10, #0x0000
	movk	x10, #0xc562, lsl #16
	movz	x11, #0x0000
	movk	x11, #0xe100, lsl #16
	add	x11, x11, #0x1000
	mov	w12, #(0x200 * 4 / 8)
3:	ldr	x13, [x10], #8
	str	x13, [x11], #8
	subs	w12, w12, #1
	b.ne	3b

	movz	w8, #0x3c00
	movk	w8, #0x1186, lsl #16
	ldr	w9, [x8]
	orr	w9, w9, #2
	str	w9, [x8]
4:	b	4b
