// Read-only probe: resolve blk_bread's offset/count units by reading the PIT
// area (magic 0x12349876 at device block 6, or byte 0xC00) and the UH start.
// Results at 0xe1000010 + slot*8 = [status u32][first4 u32].
// Copies first 8 bytes of each read to 0xe1000030 + slot*8.
.text
.globl _start
_start:
	movz	x9, #0x0000
	movk	x9, #0xe100, lsl #16
	mov	w8, #0x10ad
	str	w8, [x9]

.macro RD off, cnt, slot
	movz	x0, #0x0000
	movk	x0, #0xc560, lsl #16
	mov	w1, #0
	movz	w2, #((\off) & 0xffff)
	movk	w2, #(((\off) >> 16) & 0xffff), lsl #16
	movz	w3, #((\cnt) & 0xffff)
	movk	w3, #(((\cnt) >> 16) & 0xffff), lsl #16
	movz	x16, #0x72f4
	movk	x16, #0xf484, lsl #16
	blr	x16
	movz	x9, #0x0000
	movk	x9, #0xe100, lsl #16
	str	w0, [x9, #(0x10 + \slot * 8)]
	movz	x10, #0x0000
	movk	x10, #0xc560, lsl #16
	ldr	w11, [x10]
	str	w11, [x9, #(0x14 + \slot * 8)]
	ldr	x12, [x10]
	str	x12, [x9, #(0x30 + \slot * 8)]
.endm

	RD 6,      0x200, 0		// block 6 if units are blocks
	RD 0xc00,  0x200, 1		// byte 0xc00 if units are bytes
	RD 32384,  0x200, 2		// UH start as blocks
	RD 0xfd0000, 0x200, 3		// UH start as bytes

	movz	w8, #0x3c00
	movk	w8, #0x1186, lsl #16
	ldr	w9, [x8]
	orr	w9, w9, #2
	str	w9, [x8]
1:	b	1b
