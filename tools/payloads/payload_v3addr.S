// Is the V3 download area directly addressable with the MMU off?
// The compressed staging stream is [u32 header][payload...].  If the area is at
// 0x890010000, then [0x890010004] should equal this payload's first instruction
// word (read back from 0xe0001000).
// Results at 0xe0000000:
//   +0x00 word at 0x890010000
//   +0x04 word at 0x890010004
//   +0x08 word at 0xe0001000 (own code)
//   +0x0C 1 if +0x04 == +0x08
//   +0x10 progress marker 0x1111 (reached V3 read)
.text
.globl _start
_start:
	movz	x9, #0x0000
	movk	x9, #0xe000, lsl #16
	mov	w8, #0x1111
	str	w8, [x9, #0x10]

	movz	x10, #0x0000
	movk	x10, #0x9001, lsl 16
	movk	x10, #0x0008, lsl 32		// 0x8_9001_0000
	ldr	w11, [x10]
	str	w11, [x9]
	ldr	w12, [x10, #4]
	str	w12, [x9, #4]

	movz	x13, #0x0000
	movk	x13, #0xe000, lsl #16
	add	x13, x13, #0x1000
	ldr	w14, [x13]
	str	w14, [x9, #8]

	cmp	w12, w14
	cset	w15, eq
	str	w15, [x9, #0xc]

	mov	w8, #0x2222
	str	w8, [x9, #0x14]

	movz	w10, #0x3c00
	movk	w10, #0x1186, lsl 16
	ldr	w11, [x10]
	orr	w11, w11, #2
	str	w11, [x10]
1:	b	1b
