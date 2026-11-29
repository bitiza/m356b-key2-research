// FNV-1a 64 checksums of three 0x80000-byte flash chunks.
// Results at 0xe0000000, +8, +0x10.
.text
.globl _start
_start:
	movz	x19, #0x0000
	movk	x19, #0xe000, lsl 16

.macro CHK sector, slot
	movz	x0, #0x0000
	movk	x0, #0xc600, lsl 16
	mov	w1, #0
	movz	w2, #((\sector) & 0xffff)
	movk	w2, #(((\sector) >> 16) & 0xffff), lsl 16
	movz	w3, #0x0000
	movk	w3, #0x8, lsl 16
	movz	x16, #0x72f4
	movk	x16, #0xf484, lsl 16
	blr	x16

	movz	x4, #0x0000
	movk	x4, #0xc600, lsl 16
	mov	x1, #0x80000
	movz	x2, #0x2325
	movk	x2, #0x8422, lsl 16
	movk	x2, #0x9ce4, lsl 32
	movk	x2, #0xcbf2, lsl 48
	movz	x3, #0x01b3
	movk	x3, #0x0001, lsl 16
	movk	x3, #0x0000, lsl 32
	movk	x3, #0x0001, lsl 48
9:	ldrb	w5, [x4], #1
	eor	x2, x2, x5
	mul	x2, x2, x3
	subs	x1, x1, #1
	b.ne	9b
	movz	x6, #0x0000
	movk	x6, #0xe000, lsl 16
	str	x2, [x6, #(8 * \slot)]
.endm

	CHK 0x1000, 0
	CHK 0x1400, 1
	CHK 0x1800, 2

	movz	w8, #0x3c00
	movk	w8, #0x1186, lsl 16
	ldr	w9, [x8]
	orr	w9, w9, #2
	str	w9, [x8]
1:	b	1b
