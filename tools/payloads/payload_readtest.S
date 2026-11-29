// Read-only validation loader: runs with the MMU off (entered via mmu_disable
// returning to x30).  Proves (a) staged DRAM code executes at EL1, (b) LK's
// blk_bread is reachable with the MMU off, (c) the block I/O offset unit.
//
//   blk_bread(buf=0xc5600000, lun=0, offset=0xfd0000, count=0x200)
//   0xfd0000 = PIT UH start (32384 blocks * 512)
//
// Results at 0xe1000000:
//   +0x00  0x000010ad   loader entry marker
//   +0x04  0x00002222   reached the block-read call
//   +0x08  return code from blk_bread
//   +0x0c  1 if first 8 bytes match staged uh.bin, else 0
//   +0x10  first 4 bytes read from flash
.text
.globl _start
_start:
	movz	x9, #0x0000
	movk	x9, #0xe100, lsl #16
	mov	w8, #0x10ad
	str	w8, [x9]
	mov	w8, #0x2222
	str	w8, [x9, #4]

	movz	x0, #0x0000
	movk	x0, #0xc560, lsl #16		// read buffer
	mov	w1, #0				// lun 0
	movz	w2, #0x0000
	movk	w2, #0x00fd, lsl #16		// byte offset 0xfd0000
	mov	w3, #0x200			// 512 bytes
	movz	x16, #0x72f4
	movk	x16, #0xf484, lsl #16		// blk_bread
	blr	x16

	movz	x9, #0x0000
	movk	x9, #0xe100, lsl #16
	str	w0, [x9, #8]			// status

	movz	x10, #0x0000
	movk	x10, #0xc560, lsl #16
	ldr	x11, [x10]
	movz	x12, #0x0000
	movk	x12, #0xc530, lsl #16
	ldr	x13, [x12]
	cmp	x11, x13
	cset	w8, eq
	str	w8, [x9, #0xc]
	str	w11, [x9, #0x10]

	movz	w8, #0x3c00
	movk	w8, #0x1186, lsl #16
	ldr	w9, [x8]
	orr	w9, w9, #2
	str	w9, [x8]
1:	b	1b
