// Table-driven write-only flash (no read-back): avoids the post-write verify
// hang documented in KEY2_FUSE_ANALYSIS.md section 21.
//
// Table at 0xc5200000:
//   +0x00 u64 verify-buffer address (ignored by this payload)
//   +0x08 u32 entry count
//   +0x10 entries, 32 bytes each:
//          +0 u64 source, +8 u32 sector, +12 u32 bytes, +16 u32 lun
//
// Behaviour:
//   * the first failed blk_bwrite stops all further writes;
//   * 0xe0002000 = OR of every blk_bwrite return (nonzero => a write failed);
//   * 0xe0002004 = 0x600d on success, 0xdead if a write failed;
//   * INFORM3 (0x1186080c) is armed with 0x12345601 before the reset so the
//     next boot asks for Download Mode.
.text
.globl _start
_start:
	movz	x9, #0x0000
	movk	x9, #0xe000, lsl 16
	add	x9, x9, #0x2000
	str	wzr, [x9]
	str	wzr, [x9, #4]

	movz	x19, #0x0000
	movk	x19, #0xc520, lsl 16
	ldr	w20, [x19, #8]
	add	x21, x19, #0x10

1:	cbz	w20, 2f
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

2:	movz	x9, #0x0000
	movk	x9, #0xe000, lsl 16
	add	x9, x9, #0x2000
	ldr	w10, [x9]
	cbz	w10, 3f
	mov	w8, #0xdead
	b	4f
3:	mov	w8, #0x600d
4:	str	w8, [x9, #4]

	// persist the completion status through PARAM item 0x30 before reset.
	// DRAM at 0xE0002000 is perturbed across a reset; PARAM item 0x30 is the
	// durable channel (sections 12/18).  0x31..0x3f reset at boot, 0x40..0x49
	// are the kernel command line.
	movz	x16, #0xe5e0
	movk	x16, #0xf485, lsl 16
	mov	w0, #0x30
	ldr	w1, [x9, #4]		// 0x600d = ok, 0xdead = write failed
	mov	x2, #0
	mov	w3, #1			// save = 1
	blr	x16

	// arm INFORM3 = 0x12345601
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
5:	b	5b
