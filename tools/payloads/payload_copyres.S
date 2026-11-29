// Copy the multi-flash result block from 0xe0002000 to 0xe0000000.
.text
.globl _start
_start:
	movz	x10, #0x0000
	movk	x10, #0xe000, lsl #16
	add	x10, x10, #0x2000
	movz	x11, #0x0000
	movk	x11, #0xe000, lsl #16
	mov	w12, #0x1000
1:	ldr	x13, [x10], #8
	str	x13, [x11], #8
	subs	w12, w12, #8
	b.ne	1b
	movz	w8, #0x3c00
	movk	w8, #0x1186, lsl 16
	ldr	w9, [x8]
	orr	w9, w9, #2
	str	w9, [x8]
2:	b	2b
