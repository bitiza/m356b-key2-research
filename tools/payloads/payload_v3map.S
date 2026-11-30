// FNV-1a64 of eight 0x80000 chunks at PHYSICAL 0x89a310000..0x89a690000.
//
// Mapping probe (MMU off).  The decompressor worker writes its output to the
// *virtual* address 0x89a010000, which the LK MMU maps non-identity to physical
// 0xc5000000 (dlexec outBase).  This probe reads the *physical* 0x89a0... range
// to show it is a distinct region: it holds the staged INPUT (chunk6/chunk7),
// not the decoded output (which payload_scalechk.S reads at physical 0xc5300000).
//
// Result on SM-M356B: chunk6 @ 0x89a310000, chunk7 @ 0x89a390000, garbage beyond
// -> staged input lives at physical 0x89a010000 (high DDR), output at 0xc5000000.
.text
.globl _start
_start:
	movz	x4, #0
	movk	x4, #39473, lsl 16
	movk	x4, #8, lsl 32
	movk	x4, #0, lsl 48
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
	movz	x4, #0
	movk	x4, #39481, lsl 16
	movk	x4, #8, lsl 32
	movk	x4, #0, lsl 48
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
	movz	x4, #0
	movk	x4, #39489, lsl 16
	movk	x4, #8, lsl 32
	movk	x4, #0, lsl 48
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
	movz	x4, #0
	movk	x4, #39497, lsl 16
	movk	x4, #8, lsl 32
	movk	x4, #0, lsl 48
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
	movz	x4, #0
	movk	x4, #39505, lsl 16
	movk	x4, #8, lsl 32
	movk	x4, #0, lsl 48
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
	movz	x4, #0
	movk	x4, #39513, lsl 16
	movk	x4, #8, lsl 32
	movk	x4, #0, lsl 48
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
	movz	x4, #0
	movk	x4, #39521, lsl 16
	movk	x4, #8, lsl 32
	movk	x4, #0, lsl 48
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
	movz	x4, #0
	movk	x4, #39529, lsl 16
	movk	x4, #8, lsl 32
	movk	x4, #0, lsl 48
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

