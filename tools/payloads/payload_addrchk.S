// Probe whether 0xf5000000 is readable with the MMU off.
// 0xe0000010 = 0xaaaa (payload ran), 0xe0000000 = word read, 0xe0000014 = 0xbbbb (read ok)
.text
.globl _start
_start:
	movz	x9, #0x0000
	movk	x9, #0xe000, lsl 16
	mov	w8, #0xaaaa
	str	w8, [x9, #0x10]

	movz	x10, #0x0000
	movk	x10, #0xf500, lsl 16
	ldr	x11, [x10]
	str	x11, [x9]

	mov	w8, #0xbbbb
	str	w8, [x9, #0x14]

	movz	w10, #0x3c00
	movk	w10, #0x1186, lsl 16
	ldr	w11, [x10]
	orr	w11, w11, #2
	str	w11, [x10]
1:	b	1b
