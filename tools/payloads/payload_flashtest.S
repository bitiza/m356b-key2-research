.text
.globl _start
_start:
	movz	x9, #0x0000
	movk	x9, #0xe100, lsl #16
	mov	w8, #0x10ad
	str	w8, [x9]                       // "loader entered" marker

	movz	x19, #0x0000
	movk	x19, #0xc530, lsl #16          // staged image
	movz	x24, #0x0000
	movk	x24, #0xc550, lsl #16          // readback buffer
	mov	x20, #0                        // lun
	movz	x21, #0x7e80                   // UH block 32384
	movz	x22, #0x7da8
	movk	x22, #0x4, lsl #16             // size 0x47da8
	movz	x23, #0x74f0
	movk	x23, #0xf484, lsl #16          // blk_bwrite
	movz	x25, #0x72f4
	movk	x25, #0xf484, lsl #16          // blk_bread

	// write loop
	mov	x26, x19
	mov	x27, x21
	mov	x28, x22
wloop:
	mov	x3, #0x100000
	cmp	x28, x3
	csel	x3, x28, x3, lo
	mov	x0, x26
	mov	x1, x20
	mov	x2, x27
	blr	x23
	cbnz	w0, fail
	add	x26, x26, x3
	lsr	x8, x3, #12
	add	x27, x27, x8
	sub	x28, x28, x3
	cbnz	x28, wloop

	// readback loop
	mov	x26, x24
	mov	x27, x21
	mov	x28, x22
rloop:
	mov	x3, #0x100000
	cmp	x28, x3
	csel	x3, x28, x3, lo
	mov	x0, x26
	mov	x1, x20
	mov	x2, x27
	blr	x25
	cbnz	w0, fail
	add	x26, x26, x3
	lsr	x8, x3, #12
	add	x27, x27, x8
	sub	x28, x28, x3
	cbnz	x28, rloop

	// compare
	mov	x8, x19
	mov	x9, x24
	movz	x10, #0x7da8
	movk	x10, #0x4, lsl #16
1:	ldrb	w11, [x8], #1
	ldrb	w12, [x9], #1
	cmp	w11, w12
	b.ne	fail
	subs	x10, x10, #1
	b.ne	1b
	mov	w8, #0x600d
	b	store
fail:
	mov	w8, #0x0bad
store:
	movz	x9, #0x0000
	movk	x9, #0xe100, lsl #16
	str	w8, [x9, #4]                   // result next to the marker

	// reset
	movz	w8, #0x3c00
	movk	w8, #0x1186, lsl #16
	ldr	w9, [x8]
	orr	w9, w9, #2
	str	w9, [x8]
2:	b	2b
