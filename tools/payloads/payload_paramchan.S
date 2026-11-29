// param_set channel test + block-read probe, all with the MMU off.
//   param_set(0x40, 0xCAFE0001)                 -> proves param_set works here
//   param_set(0x41, blk_bread status)
//   param_set(0x42, first 4 bytes read at 0xfd0000)
//   param_set(0x43, first 4 bytes read at 0x600000)
.text
.globl _start
_start:
	mov	w0, #0x40
	movz	w1, #0x0001
	movk	w1, #0xcafe, lsl #16
	mov	x2, #0
	mov	w3, #1
	movz	x16, #0xe5e0
	movk	x16, #0xf485, lsl #16
	blr	x16

	// blk_bread(0xc5600000, 0, 0xfd0000, 0x200)
	movz	x0, #0x0000
	movk	x0, #0xc560, lsl #16
	mov	w1, #0
	movz	w2, #0x0000
	movk	w2, #0xfd, lsl #16
	mov	w3, #0x200
	movz	x16, #0x72f4
	movk	x16, #0xf484, lsl #16
	blr	x16
	mov	w19, w0
	movz	x10, #0x0000
	movk	x10, #0xc560, lsl #16
	ldr	w20, [x10]

	mov	w0, #0x41
	mov	w1, w19
	mov	x2, #0
	mov	w3, #1
	movz	x16, #0xe5e0
	movk	x16, #0xf485, lsl #16
	blr	x16

	mov	w0, #0x42
	mov	w1, w20
	mov	x2, #0
	mov	w3, #1
	movz	x16, #0xe5e0
	movk	x16, #0xf485, lsl #16
	blr	x16

	// blk_bread(0xc5604000, 0, 0x600000, 0x200)
	movz	x0, #0x0000
	movk	x0, #0xc560, lsl #16
	add	x0, x0, #0x4000
	mov	w1, #0
	movz	w2, #0x0000
	movk	w2, #0x60, lsl #16
	mov	w3, #0x200
	movz	x16, #0x72f4
	movk	x16, #0xf484, lsl #16
	blr	x16
	mov	w19, w0
	movz	x10, #0x0000
	movk	x10, #0xc560, lsl #16
	add	x10, x10, #0x4000
	ldr	w20, [x10]

	mov	w0, #0x43
	mov	w1, w20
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
