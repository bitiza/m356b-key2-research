.text
.globl _start
_start:
	movz	x9, #0x0000
	movk	x9, #0xe000, lsl #16
	mov	w8, #0x10ad
	str	w8, [x9]

	mrs	x0, currentel
	lsr	x0, x0, #2
	str	w0, [x9, #8]			// current EL (1..3)

	// blk_bwrite(0xc5300000, 0, 0x1000, 0x200) with the MMU off
	movz	x0, #0x0000
	movk	x0, #0xc530, lsl #16
	mov	w1, #0
	movz	w2, #0x1000
	mov	w3, #0x200
	movz	x16, #0x74f0
	movk	x16, #0xf484, lsl 16
	blr	x16

	movz	x9, #0x0000
	movk	x9, #0xe000, lsl #16
	str	w0, [x9, #4]

	movz	w10, #0x3c00
	movk	w10, #0x1186, lsl 16
	ldr	w11, [x10]
	orr	w11, w11, #2
	str	w11, [x10]
1:	b	1b
