// Dump MMU state for offline analysis (MMU off, memory reads only).
//   0xe0000000  L1[0..7]
//   0xe0003000  ttbr0_el1
//   0xe0003008  tcr_el1
//   0xe0003010  sctlr_el1
//   0xe0003018  mair_el1
//   0xe0003020  L2[0x100..0x10f] (if L1[3] is a table)
.text
.globl _start
_start:
	movz	x9, #0x0000
	movk	x9, #0xe000, lsl #16

	mrs	x0, ttbr0_el1
	str	x0, [x9, #0x3000]
	mrs	x0, tcr_el1
	str	x0, [x9, #0x3008]
	mrs	x0, sctlr_el1
	str	x0, [x9, #0x3010]
	mrs	x0, mair_el1
	str	x0, [x9, #0x3018]

	mrs	x1, ttbr0_el1
	movz	x2, #0xf000
	movk	x2, #0xffff, lsl 16
	movk	x2, #0xffff, lsl 32
	and	x1, x1, x2

	mov	x2, #0
1:	ldr	x3, [x1, x2, lsl #3]
	str	x3, [x9, x2, lsl #3]
	add	x2, x2, #1
	cmp	x2, #8
	b.lo	1b

	// if L1[3] is a table, dump L2[0x100..0x10f]
	ldr	x4, [x1, #0x18]
	and	x5, x4, #3
	cmp	x5, #3
	b.ne	done
	and	x6, x4, x2
	add	x7, x6, #0x800
	mov	x2, #0
2:	ldr	x3, [x7, x2, lsl #3]
	str	x3, [x9, #0x3020]
	add	x9, x9, #8
	add	x2, x2, #1
	cmp	x2, #16
	b.lo	2b

done:
	movz	w10, #0x3c00
	movk	w10, #0x1186, lsl 16
	ldr	w11, [x10]
	orr	w11, w11, #2
	str	w11, [x10]
3:	b	3b
