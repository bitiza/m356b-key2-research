// Read-only probe via the PARAM channel (flash-persisted):
//   item 0x31 = first word read at offset 0x1b800  (param save offset)
//   item 0x32 = first word read at offset 220      (0x1b800/512)
//   item 0x33 = first word read at offset 6        (PIT if offsets are blocks)
//   item 0x34 = first word read at offset 0xc00    (PIT if offsets are bytes)
//   item 0x35 = first word read at offset 32384    (UH start, blocks)
//   item 0x36 = first word read at offset 0xfd0000
//   item 0x37 = 0xCAFE0001 marker
.text
.globl _start
_start:
	movz	x17, #0xe5e0
	movk	x17, #0xf485, lsl #16		// param_set

.macro PS item, reg
	mov	w0, #(\item)
	mov	w1, \reg
	mov	x2, #0
	mov	w3, #1
	blr	x17
.endm

.macro RD off, item
	movz	x0, #0x0000
	movk	x0, #0xc560, lsl #16
	mov	w1, #0
	movz	w2, #((\off) & 0xffff)
	movk	w2, #(((\off) >> 16) & 0xffff), lsl #16
	mov	w3, #0x200
	movz	x16, #0x72f4
	movk	x16, #0xf484, lsl #16
	mov	x28, x17
	blr	x16
	mov	x17, x28
	movz	x10, #0x0000
	movk	x10, #0xc560, lsl #16
	ldr	w19, [x10]
	PS \item, w19
.endm

	mov	w0, #0x37
	movz	w1, #0x0001
	movk	w1, #0xcafe, lsl #16
	mov	x2, #0
	mov	w3, #1
	blr	x17

	RD 0x1b800, 0x31
	RD 220,     0x32
	RD 6,       0x33
	RD 0xc00,   0x34
	RD 32384,   0x35
	RD 0xfd0000,0x36

	movz	w8, #0x3c00
	movk	w8, #0x1186, lsl #16
	ldr	w9, [x8]
	orr	w9, w9, #2
	str	w9, [x8]
1:	b	1b
