// Table-driven flash + verify (EL1, MMU off).
//   Phase 1: write every entry (blk_bwrite)
//   Phase 2: read every entry back and compare qwords
// Table at 0xC5200000 (+8 count, entries at +0x10, 32 bytes each).
// Verify buffer 0xC6000000 (proven DRAM).
// Results at 0xE0002000:
//   +0x00 total write status
//   +0x08 total mismatched qwords (3 copies at +8/+0x10/+0x18)
//   +0x20 0x600d completion
//   +0x24 0x1234 writes-phase done
.text
.globl _start
_start:
	movz	x9, #0x0000
	movk	x9, #0xe000, lsl #16
	add	x9, x9, #0x2000
	str	wzr, [x9]
	str	xzr, [x9, #8]
	str	xzr, [x9, #0x10]
	str	xzr, [x9, #0x18]
	str	wzr, [x9, #0x20]
	str	wzr, [x9, #0x24]

	movz	x19, #0x0000
	movk	x19, #0xc520, lsl #16
	ldr	w20, [x19, #8]
	add	x21, x19, #0x10

	// ---- phase 1: writes ----
1:	cbz	w20, 3f
	movz	x16, #0x74f0
	movk	x16, #0xf484, lsl 16
	ldr	x0, [x21]
	ldr	w1, [x21, #16]
	ldr	w2, [x21, #8]
	ldr	w3, [x21, #12]
	blr	x16
	movz	x9, #0x0000
	movk	x9, #0xe000, lsl 16
	add	x9, x9, #0x2000
	ldr	w10, [x9]
	orr	w10, w10, w0
	str	w10, [x9]
	add	x21, x21, #32
	sub	w20, w20, #1
	b	1b

3:	movz	x9, #0x0000
	movk	x9, #0xe000, lsl 16
	add	x9, x9, #0x2000
	mov	w8, #0x1234
	str	w8, [x9, #0x24]

	// ---- phase 2: verify ----
	movz	x19, #0x0000
	movk	x19, #0xc520, lsl #16
	ldr	w20, [x19, #8]
	add	x21, x19, #0x10
	movz	x22, #0x0000
	movk	x22, #0xc600, lsl #16
	mov	x25, #0

4:	cbz	w20, 7f
	movz	x16, #0x72f4
	movk	x16, #0xf484, lsl 16
	mov	x0, x22
	ldr	w1, [x21, #16]
	ldr	w2, [x21, #8]
	ldr	w3, [x21, #12]
	blr	x16

	ldr	x27, [x21]
	ldr	x26, [x21, #12]
	lsr	x26, x26, #3
	mov	x28, #0
5:	cmp	x28, x26
	b.hs	6f
	ldr	x11, [x27, x28, lsl #3]
	ldr	x12, [x22, x28, lsl #3]
	cmp	x11, x12
	cset	w13, ne
	add	x25, x25, x13
	add	x28, x28, #1
	b	5b

6:	add	x21, x21, #32
	sub	w20, w20, #1
	b	4b

7:	movz	x9, #0x0000
	movk	x9, #0xe000, lsl 16
	add	x9, x9, #0x2000
	str	x25, [x9, #8]
	str	x25, [x9, #0x10]
	str	x25, [x9, #0x18]
	mov	w8, #0x600d
	str	w8, [x9, #0x20]

	movz	w10, #0x3c00
	movk	w10, #0x1186, lsl 16
	ldr	w11, [x10]
	orr	w11, w11, #2
	str	w11, [x10]
8:	b	8b
