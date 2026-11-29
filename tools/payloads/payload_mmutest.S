// MMU-on payload test: proves staged code at OUT_BASE (0xc5000000) executes
// with the MMU on, and that flash writes (param_set) work from there.
//   param_set(0x37, 0xCAFE0001, 0, 1)
//   param_set(0x38, 0xCAFE0002, 0, 1)
.text
.globl _start
_start:
	movz	x17, #0xe5e0
	movk	x17, #0xf485, lsl #16

	mov	w0, #0x37
	movz	w1, #0x0001
	movk	w1, #0xcafe, lsl #16
	mov	x2, #0
	mov	w3, #1
	blr	x17

	mov	w0, #0x38
	movz	w1, #0x0002
	movk	w1, #0xcafe, lsl #16
	mov	x2, #0
	mov	w3, #1
	blr	x17

	movz	w8, #0x3c00
	movk	w8, #0x1186, lsl #16
	ldr	w9, [x8]
	orr	w9, w9, #2
	str	w9, [x8]
1:	b	1b
