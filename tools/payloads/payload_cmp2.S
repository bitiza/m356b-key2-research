// Compare sector 0x1000 against an embedded copy of testpattern2.bin.
// Report at 0xe0000000: diff count x3, first-diff offset, status.
.text
.globl _start
_start:
	movz	x0, #0x0000
	movk	x0, #0xc560, lsl #16
	mov	w1, #0
	movz	w2, #0x1000
	mov	w3, #0x200
	movz	x16, #0x72f4
	movk	x16, #0xf484, lsl #16
	blr	x16
	mov	w20, w0

	movz	x4, #0x0000
	movk	x4, #0xc560, lsl #16
	adr	x5, pattern
	mov	x6, #0x200
	mov	x7, #0
	mov	x8, #-1
	mov	x11, #0
1:	ldrb	w9, [x4], #1
	ldrb	w10, [x5], #1
	cmp	w9, w10
	b.eq	2f
	add	x7, x7, #1
	cmp	x8, #-1
	b.ne	2f
	mov	x8, x11
2:	add	x11, x11, #1
	subs	x6, x6, #1
	b.ne	1b

	movz	x12, #0x0000
	movk	x12, #0xe000, lsl #16
	str	x7, [x12]
	str	x7, [x12, #8]
	str	x7, [x12, #0x10]
	str	x8, [x12, #0x18]
	str	w20, [x12, #0x1c]

	movz	w8, #0x3c00
	movk	w8, #0x1186, lsl #16
	ldr	w9, [x8]
	orr	w9, w9, #2
	str	w9, [x8]
3:	b	3b

	.balign 8
pattern:
	.incbin "testpattern2.bin"
