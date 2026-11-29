.text
.globl _start
_start:
	/* with the MMU off this is a physical store; DRAM survives a warm reset */
	movz	x8, #0
	movk	x8, #0xe100, lsl #16          /* 0xe1000000 */
	movz	x9, #0x5a5a
	movk	x9, #0x5a5a, lsl #16
	movk	x9, #0xc0de, lsl #32
	movk	x9, #0x1337, lsl #48          /* 0x1337c0de5a5a5a5a */
	str	x9, [x8]

	/* LK reboot_in_bl: set bit 1 of 0x11863c00 */
	movz	w8, #0x3c00
	movk	w8, #0x1186, lsl #16
	ldr	w9, [x8]
	orr	w9, w9, #2
	str	w9, [x8]
1:	b	1b
