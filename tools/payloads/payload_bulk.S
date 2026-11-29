// Bulk flash from the raw download area at 0x890010000.
// Bundle: +0x00 magic, +0x04 count, +0x10 entries[count] {sector,size,lun,off}
// entry size 16 bytes, off relative to the bundle base.
// Results at 0xe0002000: +0 status, +4 completed entries, +8 0x600d.
.text
.globl _start
_start:
	movz	x19, #0x0000
	movk	x19, #0x9001, lsl 16
	movk	x19, #0x0008, lsl 32		// 0x8_9001_0000
	ldr	w20, [x19, #4]
	add	x21, x19, #0x10
	movz	x9, #0x0000
	movk	x9, #0xe000, lsl 16
	add	x9, x9, #0x2000
	str	wzr, [x9]
	str	wzr, [x9, #4]
	mov	w24, #0

1:	cbz	w20, 2f
	ldr	w2, [x21]			// sector
	ldr	w3, [x21, #4]			// size
	ldr	w1, [x21, #8]			// lun
	ldr	w10, [x21, #12]			// offset
	add	x0, x19, x10
	movz	x16, #0x74f0
	movk	x16, #0xf484, lsl 16
	blr	x16
	movz	x9, #0x0000
	movk	x9, #0xe000, lsl 16
	add	x9, x9, #0x2000
	ldr	w11, [x9]
	orr	w11, w11, w0
	str	w11, [x9]
	add	w24, w24, #1
	str	w24, [x9, #4]
	add	x21, x21, #16
	sub	w20, w20, #1
	b	1b

2:	movz	x9, #0x0000
	movk	x9, #0xe000, lsl 16
	add	x9, x9, #0x2000
	mov	w8, #0x600d
	str	w8, [x9, #8]
	movz	w10, #0x3c00
	movk	w10, #0x1186, lsl 16
	ldr	w11, [x10]
	orr	w11, w11, #2
	str	w11, [x10]
3:	b	3b
