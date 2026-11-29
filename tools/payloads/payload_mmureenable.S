// Fallback: run MMU-off at 0xe0001000, call LK's MMU_ENABLE (0xf481d42c) and
// continue at 0xe0001100 with the MMU on.  If that works, every LK call
// (param_set / blk_bwrite) behaves exactly as in the normal download path.
//   item 0x39 = 0xCAFE0003  (continuation reached with MMU on)
//   item 0x3a = 0xCAFE0004  (second call, proves flash writes work)
.text
.globl _start
_start:
	movz	x30, #0x1100
	movk	x30, #0xe000, lsl 16
	movz	x16, #0xd42c
	movk	x16, #0xf481, lsl 16
	br	x16				// MMU_ENABLE -> ret to 0xe0001100
1:	b	1b

.org 0x100
cont:
	movz	x17, #0xe5e0
	movk	x17, #0xf485, lsl 16

	mov	w0, #0x39
	movz	w1, #0x0003
	movk	w1, #0xcafe, lsl 16
	mov	x2, #0
	mov	w3, #1
	blr	x17

	mov	w0, #0x3a
	movz	w1, #0x0004
	movk	w1, #0xcafe, lsl 16
	mov	x2, #0
	mov	w3, #1
	blr	x17

	movz	w8, #0x3c00
	movk	w8, #0x1186, lsl #16
	ldr	w9, [x8]
	orr	w9, w9, #2
	str	w9, [x8]
2:	b	2b
