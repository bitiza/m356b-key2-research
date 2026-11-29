.text
.globl _start
_start:
	// SMC(0xC2001014, 0x113 MODEL_ID read, 0, 0)
	movz	x0, #0x1014
	movk	x0, #0xc200, lsl #16
	mov	w1, #0x113
	mov	x2, #0
	mov	x3, #0
	smc	#0

	// stash x0..x3 at 0xe1000000
	movz	x8, #0
	movk	x8, #0xe100, lsl #16
	str	x0, [x8]
	str	x1, [x8, #8]
	str	x2, [x8, #16]
	str	x3, [x8, #24]

	// LK reboot_in_bl reset: bit 1 of 0x11863c00
	movz	w8, #0x3c00
	movk	w8, #0x1186, lsl #16
	ldr	w9, [x8]
	orr	w9, w9, #2
	str	w9, [x8]
1:	b	1b
