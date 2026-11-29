// FNV-1a 64 of 0x400000 bytes at 0xc5300000 -> 0xe0000000, marker 0xe0000008
.text
.globl _start
_start:
	movz	x4, #0x0000
	movk	x4, #0xc530, lsl 16
	movz	x1, #0x0000
	movk	x1, #0x3ff, lsl 16
	movz	x2, #0x2325
	movk	x2, #0x8422, lsl 16
	movk	x2, #0x9ce4, lsl 32
	movk	x2, #0xcbf2, lsl 48
	movz	x3, #0x01b3
	movk	x3, #0x0001, lsl 16
9:	ldrb	w5, [x4], #1
	eor	x2, x2, x5
	mul	x2, x2, x3
	subs	x1, x1, #1
	b.ne	9b
	movz	x6, #0x0000
	movk	x6, #0xe000, lsl 16
	str	x2, [x6]
	mov	w8, #0x4d4d
	str	w8, [x6, #8]
	movz	w10, #0x3c00
	movk	w10, #0x1186, lsl 16
	ldr	w11, [x10]
	orr	w11, w11, #2
	str	w11, [x10]
1:	b	1b
