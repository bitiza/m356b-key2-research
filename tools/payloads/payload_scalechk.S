// FNV-1a 64 of eight staged 0x80000 chunks in DRAM (scale check).
// Results at 0xe0000000 + 8*i.
.text
.globl _start
_start:
// chunk 0 @ 0xc5300000
	movz	x4, #0x0000
	movk	x4, #50480, lsl 16
	mov	x1, #0x80000
	movz	x2, #0x2325
	movk	x2, #0x8422, lsl 16
	movk	x2, #0x9ce4, lsl 32
	movk	x2, #0xcbf2, lsl 48
	movz	x3, #0x01b3
	movk	x3, #0x0100, lsl 32
0:
	ldrb	w5, [x4], #1
	eor	x2, x2, x5
	mul	x2, x2, x3
	subs	x1, x1, #1
	b.ne	0b
	movz	x6, #0x0000
	movk	x6, #0xe000, lsl 16
	str	x2, [x6, #0]
// chunk 1 @ 0xc5380000
	movz	x4, #0x0000
	movk	x4, #50488, lsl 16
	mov	x1, #0x80000
	movz	x2, #0x2325
	movk	x2, #0x8422, lsl 16
	movk	x2, #0x9ce4, lsl 32
	movk	x2, #0xcbf2, lsl 48
	movz	x3, #0x01b3
	movk	x3, #0x0100, lsl 32
1:
	ldrb	w5, [x4], #1
	eor	x2, x2, x5
	mul	x2, x2, x3
	subs	x1, x1, #1
	b.ne	1b
	movz	x6, #0x0000
	movk	x6, #0xe000, lsl 16
	str	x2, [x6, #8]
// chunk 2 @ 0xc5400000
	movz	x4, #0x0000
	movk	x4, #50496, lsl 16
	mov	x1, #0x80000
	movz	x2, #0x2325
	movk	x2, #0x8422, lsl 16
	movk	x2, #0x9ce4, lsl 32
	movk	x2, #0xcbf2, lsl 48
	movz	x3, #0x01b3
	movk	x3, #0x0100, lsl 32
2:
	ldrb	w5, [x4], #1
	eor	x2, x2, x5
	mul	x2, x2, x3
	subs	x1, x1, #1
	b.ne	2b
	movz	x6, #0x0000
	movk	x6, #0xe000, lsl 16
	str	x2, [x6, #16]
// chunk 3 @ 0xc5480000
	movz	x4, #0x0000
	movk	x4, #50504, lsl 16
	mov	x1, #0x80000
	movz	x2, #0x2325
	movk	x2, #0x8422, lsl 16
	movk	x2, #0x9ce4, lsl 32
	movk	x2, #0xcbf2, lsl 48
	movz	x3, #0x01b3
	movk	x3, #0x0100, lsl 32
3:
	ldrb	w5, [x4], #1
	eor	x2, x2, x5
	mul	x2, x2, x3
	subs	x1, x1, #1
	b.ne	3b
	movz	x6, #0x0000
	movk	x6, #0xe000, lsl 16
	str	x2, [x6, #24]
// chunk 4 @ 0xc5500000
	movz	x4, #0x0000
	movk	x4, #50512, lsl 16
	mov	x1, #0x80000
	movz	x2, #0x2325
	movk	x2, #0x8422, lsl 16
	movk	x2, #0x9ce4, lsl 32
	movk	x2, #0xcbf2, lsl 48
	movz	x3, #0x01b3
	movk	x3, #0x0100, lsl 32
4:
	ldrb	w5, [x4], #1
	eor	x2, x2, x5
	mul	x2, x2, x3
	subs	x1, x1, #1
	b.ne	4b
	movz	x6, #0x0000
	movk	x6, #0xe000, lsl 16
	str	x2, [x6, #32]
// chunk 5 @ 0xc5580000
	movz	x4, #0x0000
	movk	x4, #50520, lsl 16
	mov	x1, #0x80000
	movz	x2, #0x2325
	movk	x2, #0x8422, lsl 16
	movk	x2, #0x9ce4, lsl 32
	movk	x2, #0xcbf2, lsl 48
	movz	x3, #0x01b3
	movk	x3, #0x0100, lsl 32
5:
	ldrb	w5, [x4], #1
	eor	x2, x2, x5
	mul	x2, x2, x3
	subs	x1, x1, #1
	b.ne	5b
	movz	x6, #0x0000
	movk	x6, #0xe000, lsl 16
	str	x2, [x6, #40]
// chunk 6 @ 0xc5600000
	movz	x4, #0x0000
	movk	x4, #50528, lsl 16
	mov	x1, #0x80000
	movz	x2, #0x2325
	movk	x2, #0x8422, lsl 16
	movk	x2, #0x9ce4, lsl 32
	movk	x2, #0xcbf2, lsl 48
	movz	x3, #0x01b3
	movk	x3, #0x0100, lsl 32
6:
	ldrb	w5, [x4], #1
	eor	x2, x2, x5
	mul	x2, x2, x3
	subs	x1, x1, #1
	b.ne	6b
	movz	x6, #0x0000
	movk	x6, #0xe000, lsl 16
	str	x2, [x6, #48]
// chunk 7 @ 0xc5680000
	movz	x4, #0x0000
	movk	x4, #50536, lsl 16
	mov	x1, #0x80000
	movz	x2, #0x2325
	movk	x2, #0x8422, lsl 16
	movk	x2, #0x9ce4, lsl 32
	movk	x2, #0xcbf2, lsl 48
	movz	x3, #0x01b3
	movk	x3, #0x0100, lsl 32
7:
	ldrb	w5, [x4], #1
	eor	x2, x2, x5
	mul	x2, x2, x3
	subs	x1, x1, #1
	b.ne	7b
	movz	x6, #0x0000
	movk	x6, #0xe000, lsl 16
	str	x2, [x6, #56]
	movz	w8, #0x3c00
	movk	w8, #0x1186, lsl 16
	ldr	w9, [x8]
	orr	w9, w9, #2
	str	w9, [x8]
1:	b	1b

