// Read-only verification:
//   sector 0x1000  -> 0xc5600000, first 8 words -> 0xe0000000..0x1c
//   sector 0x3f400 -> 0xc5700000, first 2 words -> 0xe0000020/0x24
//   marker -> 0xe0000028, statuses at 0xe000002c/0x30
.text
.globl _start
_start:
	movz	x9, #0x0000
	movk	x9, #0xe000, lsl #16
	mov	w8, #0x10ad
	str	w8, [x9]

	// sector 0x1000 -> 0xc5600000
	movz	x0, #0x0000
	movk	x0, #0xc560, lsl #16
	mov	w1, #0
	movz	w2, #0x1000
	mov	w3, #0x200
	movz	x16, #0x72f4
	movk	x16, #0xf484, lsl #16
	blr	x16
	movz	x9, #0x0000
	movk	x9, #0xe000, lsl #16
	str	w0, [x9, #0x2c]
	movz	x10, #0x0000
	movk	x10, #0xc560, lsl #16
	mov	w12, #8
	mov	x13, #0
1:	ldr	w11, [x10, x13, lsl #2]
	str	w11, [x9, x13, lsl #2]
	add	x13, x13, #1
	cmp	x13, x12
	b.lo	1b

	// sector 0x3f400 -> 0xc5700000
	movz	x0, #0x0000
	movk	x0, #0xc570, lsl #16
	mov	w1, #0
	movz	w2, #0xf400
	movk	w2, #0x3, lsl #16
	mov	w3, #0x200
	movz	x16, #0x72f4
	movk	x16, #0xf484, lsl #16
	blr	x16
	movz	x9, #0x0000
	movk	x9, #0xe000, lsl #16
	str	w0, [x9, #0x30]
	movz	x10, #0x0000
	movk	x10, #0xc570, lsl #16
	ldr	w11, [x10]
	str	w11, [x9, #0x20]
	ldr	w11, [x10, #4]
	str	w11, [x9, #0x24]

	movz	w8, #0x3c00
	movk	w8, #0x1186, lsl #16
	ldr	w9, [x8]
	orr	w9, w9, #2
	str	w9, [x8]
2:	b	2b
