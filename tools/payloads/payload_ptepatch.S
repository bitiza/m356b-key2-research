// Make the 2 MB block containing 0xe0000000 Normal (WB), RW, executable, then
// enable the MMU and continue in place.  Requires a 4 KB granule, TTBR0 walk.
// Falls back to the 1 GB block path if L1 is a block; handles an L3 page too.
//   item 0x3c = 0xCAFE000C  (proves MMU-on execution + flash write)
.text
.globl _start
_start:
	movz	x9, #0x0000
	movk	x9, #0xe000, lsl #16
	mov	w8, #0xbeef
	str	w8, [x9, #0x3000]		// pre-MMU marker

	mrs	x1, ttbr0_el1
	movz	x2, #0xf000
	movk	x2, #0xffff, lsl 16
	movk	x2, #0xffff, lsl 32		// 0x0000FFFFFFFFF000
	and	x1, x1, x2			// L1 table base

	add	x3, x1, #0x18			// L1[3] for 0xe0000000
	ldr	x4, [x3]
	and	x5, x4, #3
	cmp	x5, #3
	b.ne	l1_block

	and	x6, x4, x2			// L2 base
	add	x7, x6, #0x800			// L2[0x100]
	ldr	x8, [x7]
	and	x9, x8, #3
	cmp	x9, #1
	b.eq	l2_block
	cmp	x9, #3
	b.eq	l3_page
	b	done

l1_block:					// 1 GB block covering 0xe0000000
	movz	x10, #0x0000
	movk	x10, #0xffff, lsl 16
	movk	x10, #0xc000, lsl 32		// 0x0000FFFFC0000000
	and	x4, x4, x10
	movz	x11, #0x705
	orr	x4, x4, x11
	str	x4, [x3]
	b	done

l2_block:					// 2 MB block
	movz	x10, #0x0000
	movk	x10, #0xe000, lsl 16
	movk	x10, #0xffff, lsl 32		// 0x0000FFFFFFE00000
	and	x8, x8, x10
	movz	x11, #0x705
	orr	x8, x8, x11
	str	x8, [x7]
	b	done

l3_page:					// 4 KB page for 0xe0000000
	and	x6, x8, x2			// L3 base
	add	x7, x6, #0x0			// L3 index 0 for 0xe0000000
	ldr	x8, [x7]
	and	x8, x8, x2
	movz	x11, #0x703
	orr	x8, x8, x11
	str	x8, [x7]

done:
	dsb	sy
	tlbi	vmalle1
	dsb	sy
	isb
	ic	iallu
	dsb	sy
	isb

	mrs	x0, sctlr_el1
	movz	x11, #5
	orr	x0, x0, x11			// M | C
	msr	sctlr_el1, x0
	isb

	movz	x9, #0x0000
	movk	x9, #0xe000, lsl #16
	mov	w8, #0xc0de
	str	w8, [x9, #0x3004]		// post-MMU marker

	mov	w0, #0x3c
	movz	w1, #0x000c
	movk	w1, #0xcafe, lsl #16
	mov	x2, #0
	mov	w3, #1
	movz	x16, #0xe5e0
	movk	x16, #0xf485, lsl 16
	blr	x16

	movz	w8, #0x3c00
	movk	w8, #0x1186, lsl 16
	ldr	w9, [x8]
	orr	w9, w9, #2
	str	w9, [x8]
1:	b	1b
