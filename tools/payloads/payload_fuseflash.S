// Combined KEY2 fuse + resigned-set flash, single MMU-off EL1 payload.
// Key-free: otp_data is host-staged at 0xE0002000.
//
// EXECUTION ORDER (all validation precedes the first irreversible SMC):
//   PRE-FLIGHT (no fuse yet; failures RESET -> stock BL still valid):
//     1. table magic (0x45535546 "FUSE") at 0xC5200000
//     2. entry count in [1, 46]
//     3. bundle FNV-1a-32 over [0xC5300000, +total_bytes) == expected
//     4. otp_data: key_len==0x20, crc32(key)==checksum, zero padding
//     5. entry bounds: src in bundle, bytes in [1,0xFF000], lun in {0,1,4}
//   FUSE (irreversible; failures HALT, never reset):
//     6. SMC 0xC2001014 x1=0x16 (OTP_WRITE_KEY2) x2=&otp_data
//     7. SMC 0xC2001014 x1=0x17 (OTP_USE_KEY2)
//     8. SMC 0xC2001014 x1=0x101 (USE_ROM_SEC_BOOT_KEY read) -> diagnostic only
//   FLASH (post-fuse; failure HALT, never reset -> reset would brick):
//     9. blk_bwrite loop (sboot.bin LAST, per table order)
//   SUCCESS:
//    10. INFORM3 = 0x12345601 + warm reset
//
// Table (0xC5200000):
//   +0x00 u32 magic 0x45535546    +0x04 u32 count    +0x08 u32 total_bytes
//   +0x0c u32 expected_fnv32      +0x10 entries (32 B):
//        +0 u64 src   +8 u32 sector   +12 u32 bytes   +16 u32 lun
//
// Status (best-effort DRAM, 0xE0003000):
//   +0x00 marker (0x100 start, 0x110 preflight-ok, 0x120 key2-written,
//                0x130 key2-enabled, 0x140 flash-start, 0x150 flash-done,
//                0x1ff aborted)
//   +0x04 0x16 return   +0x08 0x17 return   +0x0c 0x101 read
//   +0x10 abort reason  +0x14 detail
// Abort reasons: 1=magic 2=count 3=bundle-hash 4=otp-crc 5=otp-pad 6=otp-len
//                7=entry-bounds 8=write-key2 9=enable-key2 10=flash-fail
//
// NOTE: 0x101 is diagnostic only (post-fuse polarity unverified).  Gating is
// on 0x16/0x17 return codes.  Do not add a 0x101 gate until pinned.
.text
.globl _start
_start:
	movz	x19, #0x0000
	movk	x19, #0xe000, lsl 16
	add	x19, x19, #0x3000		// status base
	// Zero marker/ret16 (+0x00), ret17/read101 (+0x08), reason/detail
	// (+0x10).  Three aligned 64-bit stores cover +0x00..+0x17; do NOT add an
	// 8-byte store at +0x14 (unaligned -> alignment fault before the marker).
	str	xzr, [x19]
	str	xzr, [x19, #8]
	str	xzr, [x19, #0x10]
	mov	w8, #0x100
	str	w8, [x19]

	// ---- PRE-FLIGHT 1: table magic ----
	movz	x20, #0x0000
	movk	x20, #0xc520, lsl 16
	ldr	w8, [x20]
	movz	w9, #0x5546
	movk	w9, #0x4553, lsl 16		// 0x45535546
	cmp	w8, w9
	b.ne	abort_pre		// reason 1

	// ---- PRE-FLIGHT 2: count in [1,46] ----
	ldr	w22, [x20, #4]
	cbz	w22, abort_pre2		// reason 2
	cmp	w22, #46
	b.hi	abort_pre2

	// ---- PRE-FLIGHT 3: bundle FNV-1a-32 ----
	ldr	w23, [x20, #8]			// total_bytes
	movz	x0, #0x0000
	movk	x0, #0xc530, lsl 16		// bundle base
	mov	x1, x23
	bl	fnv32
	ldr	w9, [x20, #0xc]		// expected
	cmp	w2, w9
	b.ne	abort_pre3		// reason 3

	// ---- PRE-FLIGHT 4: otp_data ----
	movz	x20, #0x0000
	movk	x20, #0xe000, lsl 16
	add	x20, x20, #0x2000		// &otp_data
	ldr	w8, [x20, #0x80]		// key_len
	cmp	w8, #0x20
	b.ne	abort_pre6		// reason 6
	// crc32(key[0:32]) == checksum
	mov	x0, x20
	mov	x1, #0x20
	bl	crc32
	ldr	w8, [x20, #0x84]		// checksum
	cmp	w2, w8
	b.ne	abort_pre4		// reason 4
	// zero padding +0x20..+0x7F (96 B) and reserved +0x88..+0xBF (24 B)
	mov	x0, x20
	add	x0, x0, #0x20
	mov	x1, #96
	bl	chkzero
	cbnz	w2, abort_pre5		// reason 5
	add	x0, x20, #0x88
	mov	x1, #24
	bl	chkzero
	cbnz	w2, abort_pre5

	// ---- PRE-FLIGHT 5: entry bounds ----
	movz	x20, #0x0000
	movk	x20, #0xc520, lsl 16
	ldr	w23, [x20, #8]			// total_bytes
	movz	x24, #0x0000
	movk	x24, #0xc530, lsl 16		// bundle base
	add	x24, x24, x23			// bundle end
	ldr	w22, [x20, #4]			// count
	add	x21, x20, #0x10			// first entry
bounds_loop:
	cbz	w22, preflight_ok
	ldr	x0, [x21]			// src
	ldr	w1, [x21, #16]			// lun
	ldr	w3, [x21, #12]			// bytes
	// src >= base
	movz	x9, #0x0000
	movk	x9, #0xc530, lsl 16
	cmp	x0, x9
	b.lo	abort_pre7		// reason 7
	// src + bytes <= end
	add	x10, x0, x3
	cmp	x10, x24
	b.hi	abort_pre7
	// bytes in [1, 0xFF000]
	cbz	w3, abort_pre7
	movz	w9, #0xf000
	movk	w9, #0x000f, lsl 16		// 0xFF000
	cmp	w3, w9
	b.hi	abort_pre7
	// lun in {0,1,4}
	cbz	w1, bounds_next
	cmp	w1, #1
	b.eq	bounds_next
	cmp	w1, #4
	b.ne	abort_pre7
bounds_next:
	add	x21, x21, #32
	sub	w22, w22, #1
	b	bounds_loop

preflight_ok:
	movz	x19, #0x0000
	movk	x19, #0xe000, lsl 16
	add	x19, x19, #0x3000
	mov	w8, #0x110
	str	w8, [x19]

	// ---- FUSE 6: write KEY2 (failure -> HALT) ----
	movz	x0, #0x1014
	movk	x0, #0xc200, lsl 16
	mov	w1, #0x16
	movz	x2, #0x0000
	movk	x2, #0xe000, lsl 16
	add	x2, x2, #0x2000		// &otp_data
	mov	x3, #0
	smc	#0
	movz	x19, #0x0000
	movk	x19, #0xe000, lsl 16
	add	x19, x19, #0x3000
	str	w0, [x19, #4]
	cbnz	w0, halt_write		// reason 8, HALT
	mov	w8, #0x120
	str	w8, [x19]

	// ---- FUSE 7: enable KEY2 (failure -> HALT) ----
	movz	x0, #0x1014
	movk	x0, #0xc200, lsl 16
	mov	w1, #0x17
	mov	x2, #0
	mov	x3, #0
	smc	#0
	movz	x19, #0x0000
	movk	x19, #0xe000, lsl 16
	add	x19, x19, #0x3000
	str	w0, [x19, #8]
	cbnz	w0, halt_enable		// reason 9, HALT
	mov	w8, #0x130
	str	w8, [x19]

	// ---- FUSE 8: confirm read (diagnostic only) ----
	movz	x0, #0x1014
	movk	x0, #0xc200, lsl 16
	mov	w1, #0x101
	mov	x2, #0
	mov	x3, #0
	smc	#0
	movz	x19, #0x0000
	movk	x19, #0xe000, lsl 16
	add	x19, x19, #0x3000
	str	w0, [x19, #0xc]

	// ---- FLASH 9: resigned set (failure -> HALT) ----
	mov	w8, #0x140
	str	w8, [x19]
	movz	x20, #0x0000
	movk	x20, #0xc520, lsl 16
	ldr	w22, [x20, #4]			// count
	add	x21, x20, #0x10
flash_loop:
	cbz	w22, flash_done
	movz	x16, #0x74f0
	movk	x16, #0xf484, lsl 16		// blk_bwrite
	ldr	x0, [x21]
	ldr	w1, [x21, #16]
	ldr	w2, [x21, #8]
	ldr	w3, [x21, #12]
	blr	x16
	cbnz	w0, halt_flash		// reason 10, HALT
	add	x21, x21, #32
	sub	w22, w22, #1
	b	flash_loop

flash_done:
	movz	x19, #0x0000
	movk	x19, #0xe000, lsl 16
	add	x19, x19, #0x3000
	mov	w8, #0x150
	str	w8, [x19]
	b	do_reset

	// ---- pre-flight aborts (no fuse yet -> RESET is safe) ----
abort_pre:
	mov	w8, #1
	b	abort_pre_common
abort_pre2:
	mov	w8, #2
	b	abort_pre_common
abort_pre3:
	mov	w8, #3
	b	abort_pre_common
abort_pre4:
	mov	w8, #4
	b	abort_pre_common
abort_pre5:
	mov	w8, #5
	b	abort_pre_common
abort_pre6:
	mov	w8, #6
	b	abort_pre_common
abort_pre7:
	mov	w8, #7
abort_pre_common:
	movz	x19, #0x0000
	movk	x19, #0xe000, lsl 16
	add	x19, x19, #0x3000
	str	w8, [x19, #0x10]
	mov	w8, #0x1ff
	str	w8, [x19]
	b	do_reset

	// ---- post-fuse aborts (fuse may have taken -> HALT, never reset) ----
halt_write:
	mov	w8, #8
	str	w8, [x19, #0x10]
	mov	w8, #0x1ff
	str	w8, [x19]
	b	spin
halt_enable:
	mov	w8, #9
	str	w8, [x19, #0x10]
	mov	w8, #0x1ff
	str	w8, [x19]
	b	spin
halt_flash:
	movz	x19, #0x0000
	movk	x19, #0xe000, lsl 16
	add	x19, x19, #0x3000
	str	w0, [x19, #0x14]		// detail = blk_bwrite return
	mov	w8, #10
	str	w8, [x19, #0x10]
	mov	w8, #0x1ff
	str	w8, [x19]
	b	spin

	// ---- reset (success or safe pre-flight abort) ----
do_reset:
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
spin:
	b	spin

	// ---- FNV-1a-32: [x0, x0+x1) -> w2 ----
fnv32:
	movz	w2, #0x9dc5
	movk	w2, #0x811c, lsl 16		// basis 0x811c9dc5
	movz	w3, #0x0193
	movk	w3, #0x0100, lsl 16		// prime 0x01000193
1:	cbz	x1, 2f
	ldrb	w4, [x0], #1
	eor	w2, w2, w4
	mul	w2, w2, w3
	sub	x1, x1, #1
	b	1b
2:	ret

	// ---- zlib crc32: [x0, x0+x1) -> w2 ----
crc32:
	mvn	w2, wzr			// 0xFFFFFFFF
	movz	w8, #0x8320
	movk	w8, #0xedb8, lsl 16		// poly 0xEDB88320
1:	cbz	x1, 3f
	ldrb	w4, [x0], #1
	eor	w2, w2, w4
	mov	w5, #8
2:	lsr	w6, w2, #1
	and	w7, w2, #1
	cbz	w7, 4f
	eor	w6, w6, w8
4:	mov	w2, w6
	subs	w5, w5, #1
	b.ne	2b
	sub	x1, x1, #1
	b	1b
3:	mvn	w2, w2			// final xor
	ret

	// ---- zero check: [x0, x0+x1) all zero -> w2=0 if clean ----
chkzero:
	mov	w2, #0
1:	cbz	x1, 2f
	ldrb	w4, [x0], #1
	orr	w2, w2, w4
	sub	x1, x1, #1
	b	1b
2:	ret
