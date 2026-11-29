// Minimal payload: write 0xdead at 0xe0000000 and reset.
.text
.globl _start
_start:
	movz	x9, #0x0000
	movk	x9, #0xe000, lsl 16
	mov	w8, #0xdead
	str	w8, [x9]
	movz	w10, #0x3c00
	movk	w10, #0x1186, lsl 16
	ldr	w11, [x10]
	orr	w11, w11, #2
	str	w11, [x10]
1:	b	1b
