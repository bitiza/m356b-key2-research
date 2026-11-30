// Single-(lun,sector) read/verify/write probe with durable PARAM result.
//   Table at 0xc5200000:
//     +0x00 u32 lun
//     +0x04 u32 sector  (byte offset; 0 = first sector of the LUN)
//     +0x08 u32 mode    (0 = read + FNV-1a-32 hash -> PARAM 0x30,
//                        1 = read + write-identical -> PARAM 0x30 = bwrite ret)
//   Read buffer 0xc5600000 (512 bytes).
//
//   Durable result (survives reset; sections 12/18):
//     PARAM item 0x30  =  mode 0: FNV-1a-32 of the sector bytes
//                         mode 1: blk_bwrite return code (0 = accepted)
//
//   Best-effort DRAM (perturbed across reset; not dependable):
//     0xe0002000 = blk_bread return code
//     0xe0002004 = mode 0: hash,  mode 1: blk_bwrite return code
//
//   Order is bread -> bwrite (mode 1), which is the safe direction: section 21
//   only records a crash for bread *after* bwrite.  bread is the first call, so
//   if a LUN is unreadable the device hangs read-only (no corruption).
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
	ldr	w20, [x19]			// lun
	ldr	w21, [x19, #4]			// sector (byte offset)
	ldr	w22, [x19, #8]			// mode

	// blk_bread(buf=0xc5600000, lun, sector, 512)
	movz	x0, #0x0000
	movk	x0, #0xc560, lsl 16
	mov	w1, w20
	mov	w2, w21
	mov	w3, #0x200
	movz	x16, #0x72f4
	movk	x16, #0xf484, lsl 16
	blr	x16
	mov	w19, w0			// bread ret

	movz	x9, #0x0000
	movk	x9, #0xe000, lsl 16
	add	x9, x9, #0x2000
	str	w19, [x9]			// bread ret -> DRAM

	cbnz	w22, 1f

	// ---- mode 0: FNV-1a-32 of the 512 bytes at 0xc5600000 ----
	movz	x23, #0x0000
	movk	x23, #0xc560, lsl 16
	movz	w24, #0x9dc5
	movk	w24, #0x811c, lsl 16		// basis 0x811c9dc5
	movz	w25, #0x0193
	movk	w25, #0x0100, lsl 16		// prime 0x01000193
	mov	w26, #0x200
2:	ldrb	w27, [x23], #1
	eor	w24, w24, w27
	mul	w24, w24, w25
	subs	w26, w26, #1
	b.ne	2b
	str	w24, [x9, #4]			// hash -> DRAM
	movz	x16, #0xe5e0
	movk	x16, #0xf485, lsl 16
	mov	w0, #0x30
	mov	w1, w24
	mov	x2, #0
	mov	w3, #1				// save = 1
	blr	x16
	b	3f

1:	// ---- mode 1: write the identical bytes back ----
	movz	x0, #0x0000
	movk	x0, #0xc560, lsl 16
	mov	w1, w20			// lun
	mov	w2, w21			// sector
	mov	w3, #0x200
	movz	x16, #0x74f0
	movk	x16, #0xf484, lsl 16
	blr	x16
	mov	w23, w0			// bwrite ret
	str	w23, [x9, #4]			// bwrite ret -> DRAM
	movz	x16, #0xe5e0
	movk	x16, #0xf485, lsl 16
	mov	w0, #0x30
	mov	w1, w23
	mov	x2, #0
	mov	w3, #1				// save = 1
	blr	x16

3:	// arm INFORM3 = 0x12345601 and warm-reset back into Download Mode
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
4:	b	4b
