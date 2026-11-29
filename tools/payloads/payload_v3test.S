.text
.globl _start
_start:
	mov	w0, #0x3b
	movz	w1, #0x0009
	movk	w1, #0xcafe, lsl #16
	mov	x2, #0
	mov	w3, #1
	movz	x16, #0xe5e0
	movk	x16, #0xf485, lsl #16
	blr	x16
	movz	w8, #0x3c00
	movk	w8, #0x1186, lsl #16
	ldr	w9, [x8]
	orr	w9, w9, #2
	str	w9, [x8]
1:	b	1b
