// Table-driven flash + optional verify (EL1, MMU off).
//   Phase 1: write every entry (blk_bwrite)
//   Phase 2: read every entry back and compare qwords  (OFF by default)
//
// Table at 0xC5200000:
//   +0x00  u64 verify-buffer address (0 = skip phase 2)
//   +0x08  u32 entry count
//   +0x0C  u32 reserved
//   +0x10  entries, 32 bytes each:
//            +0  u64 source address in DRAM
//            +8  u32 sector
//            +12 u32 byte count
//            +16 u32 lun
//            +20 u32 pad
//
// Results at 0xE0002000 (best effort; DRAM is not reliable across a reset):
//   +0x00 total write status (OR of every blk_bwrite return)
//   +0x08 total mismatched qwords (3 copies at +8/+0x10/+0x18)
//   +0x20 0x600d = finished, 0xdead = a write failed
//   +0x24 0x1234 = write phase left
//
// Safety:
//   * the first failed blk_bwrite stops all further writes;
//   * the verify buffer is supplied by the host and must be outside the staged
//     range (the old hardcoded 0xC6000000 overlapped the 38 MB bundle);
//   * phase 2 is off unless the host sets a verify buffer, because MMU-off
//     blk_bread immediately after blk_bwrite crashes the block driver
//     (KEY2_FUSE_ANALYSIS.md section 21);
//   * INFORM3 (0x1186080c) is armed with 0x12345601 before the reset so the
//     next boot asks for Download Mode.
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
	ldr	x22, [x19]		// verify buffer (0 = skip)
	ldr	w20, [x19, #8]
	add	x21, x19, #0x10
	mov	w23, #0			// 0 = no write error yet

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
	cbnz	w0, 2f			// stop on the first failed write
	add	x21, x21, #32
	sub	w20, w20, #1
	b	1b

2:	mov	w23, #1			// write error -> skip everything else
3:	movz	x9, #0x0000
	movk	x9, #0xe000, lsl 16
	add	x9, x9, #0x2000
	mov	w8, #0x1234
	str	w8, [x9, #0x24]
	mov	x25, #0
	cbnz	w23, 7f			// a failed write skips verification
	cbz	x22, 7f			// no verify buffer -> skip verification

	// ---- phase 2: verify (opt-in) ----
	movz	x19, #0x0000
	movk	x19, #0xc520, lsl 16
	ldr	w20, [x19, #8]
	add	x21, x19, #0x10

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
	cbz	w23, 9f
	mov	w8, #0xdead
	str	w8, [x9, #0x20]
	b	10f
9:	mov	w8, #0x600d
	str	w8, [x9, #0x20]

10:	// persist the completion status through PARAM item 0x30 before reset.
	// DRAM at 0xE0002000 is perturbed across a reset (section 42); PARAM item
	// 0x30 is the durable channel proven in sections 12/18.  Items 0x31..0x3f
	// are re-defaulted at boot, and 0x40..0x49 are the kernel command line.
	movz	x16, #0xe5e0
	movk	x16, #0xf485, lsl 16
	mov	w0, #0x30
	ldr	w1, [x9, #0x20]		// 0x600d = ok, 0xdead = write failed
	mov	x2, #0
	mov	w3, #1			// save = 1
	blr	x16

	// arm INFORM3 = 0x12345601 so the reset asks for Download Mode
	movz	w8, #0x5601
	movk	w8, #0x1234, lsl 16
	movz	w9, #0x080c
	movk	w9, #0x1186, lsl 16
	str	w8, [x9]

	movz	w10, #0x3c00
	movk	w10, #0x1186, lsl 16
	ldr	w11, [x10]
	orr	w11, w11, #2
	str	w11, [x10]
11:	b	11b
