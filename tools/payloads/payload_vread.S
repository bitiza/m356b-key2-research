// Read sector 0x1000 into 0xc5600000, hash it (FNV-1a 64), and store the hash
// three times so DRAM retention noise can be out-voted.
//   0xc5600000  0x200 bytes of data
//   0xc5600200  hash copy 1
//   0xc5600208  hash copy 2
//   0xc5600210  hash copy 3
//   0xc5600218  status
.text
.globl _start
_start:
	movz	x0, #0x0000
	movk	x0, #0xc560, lsl #16
	mov	w1, #0
	movz	w2, #0x1000
	mov	w3, #0x200
	movz	x16, #0x72f4
	movk	x16, #0xf484, lsl #16
	blr	x16
	mov	w19, w0

	movz	x0, #0x0000
	movk	x0, #0xc560, lsl #16
	mov	x4, x0
	mov	x1, #0x200
	movz	x2, #0x2325
	movk	x2, #0x8422, lsl #16
	movk	x2, #0x9ce4, lsl #32
	movk	x2, #0xcbf2, lsl #48
	movz	x3, #0x01b3
	movk	x3, #0x0001, lsl #16
	movk	x3, #0x0000, lsl #32
	movk	x3, #0x0001, lsl #48
1:	ldrb	w5, [x4], #1
	eor	x2, x2, x5
	mul	x2, x2, x3
	subs	x1, x1, #1
	b.ne	1b

	movz	x6, #0x0000
	movk	x6, #0xc560, lsl #16
	add	x6, x6, #0x200
	str	x2, [x6]
	str	x2, [x6, #8]
	str	x2, [x6, #0x10]
	str	w19, [x6, #0x18]

	movz	w8, #0x3c00
	movk	w8, #0x1186, lsl #16
	ldr	w9, [x8]
	orr	w9, w9, #2
	str	w9, [x8]
2:	b	2b
