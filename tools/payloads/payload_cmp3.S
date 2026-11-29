// Read-only check: compare sector 0x1000 with testpattern.bin and sector 0x1008
// with testpattern2.bin.  Diff counts go to 0xe0000000 and 0xe0000008.
.text
.globl _start
_start:
	// sector 0x1000 vs pattern 1
	movz	x0, #0x0000
	movk	x0, #0xc560, lsl #16
	mov	w1, #0
	movz	w2, #0x1000
	mov	w3, #0x200
	movz	x16, #0x72f4
	movk	x16, #0xf484, lsl 16
	blr	x16
	movz	x4, #0x0000
	movk	x4, #0xc560, lsl #16
	adr	x5, pat1
	mov	x6, #0x200
	mov	x7, #0
1:	ldrb	w9, [x4], #1
	ldrb	w10, [x5], #1
	cmp	w9, w10
	cset	w11, ne
	add	x7, x7, x11
	subs	x6, x6, #1
	b.ne	1b
	movz	x12, #0x0000
	movk	x12, #0xe000, lsl #16
	str	x7, [x12]

	// sector 0x1008 vs pattern 2
	movz	x0, #0x0000
	movk	x0, #0xc560, lsl #16
	mov	w1, #0
	movz	w2, #0x1008
	mov	w3, #0x200
	movz	x16, #0x72f4
	movk	x16, #0xf484, lsl 16
	blr	x16
	movz	x4, #0x0000
	movk	x4, #0xc560, lsl #16
	adr	x5, pat2
	mov	x6, #0x200
	mov	x7, #0
2:	ldrb	w9, [x4], #1
	ldrb	w10, [x5], #1
	cmp	w9, w10
	cset	w11, ne
	add	x7, x7, x11
	subs	x6, x6, #1
	b.ne	2b
	movz	x12, #0x0000
	movk	x12, #0xe000, lsl #16
	str	x7, [x12, #8]

	movz	w8, #0x3c00
	movk	w8, #0x1186, lsl 16
	ldr	w9, [x8]
	orr	w9, w9, #2
	str	w9, [x8]
3:	b	3b

	.balign 8
pat1:
	.incbin "testpattern.bin"
	.balign 8
pat2:
	.incbin "testpattern2.bin"
