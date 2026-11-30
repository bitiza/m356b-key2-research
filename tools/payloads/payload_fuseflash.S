// Combined KEY2 fuse + resigned-set flash, in a single MMU-off EL1 payload.
// No key material in this source: the otp_data (key + crc32) is staged by the
// host at 0xE0002000; the flash table/data are staged at 0xC5200000/0xC5300000.
//
// Order (M35_FUSE_RUNBOOK.md; no intervening reboot allowed):
//   1. sanity: otp_data key_len == 0x20
//   2. SMC 0xC2001014 x1=0x16 (OTP_WRITE_KEY2) x2=&otp_data  -> write KEY2
//   3. SMC 0xC2001014 x1=0x17 (OTP_USE_KEY2)   x2=0          -> enable KEY2
//   4. SMC 0xC2001014 x1=0x101 (USE_ROM_SEC_BOOT_KEY read)   -> record (diagnostic)
//   5. flash the resigned set via blk_bwrite, sboot.bin LAST
//   6. INFORM3 = 0x12345601 + warm reset
//
// Abort-on-error.  Pre-confirm aborts (key_len mismatch, 0x16/0x17 non-zero)
// reset immediately: the use-key bit is still unset, so the stock BL still
// boots -> recoverable.  A flash failure AFTER a confirmed fuse is
// unrecoverable (the reason is recorded but the reset still runs).
//
// Status (best-effort DRAM, 0xE0003000):
//   +0x00 stage marker (0x100 start, 0x101 key2-written, 0x102 key2-enabled,
//                      0x103 flash-start, 0x104 flash-done, 0x1ff aborted)
//   +0x04 0x16 return     +0x08 0x17 return     +0x0c 0x101 read value
//   +0x10 abort reason    +0x14 flash error return
//
// NOTE (open item): the 0x101 read is recorded but NOT gating here, because its
// post-fuse polarity is unverified (runbook section 6.1).  Gating is on the
// 0x16/0x17 return codes only.  Do not add a 0x101 gate until the fused-state
// value is pinned, or a false "unchanged" read would abort after a successful
// fuse and reset into a brick.
.text
.globl _start
_start:
	// ---- init: clear status, marker = started ----
	movz	x19, #0x0000
	movk	x19, #0xe000, lsl 16
	add	x19, x19, #0x3000
	str	xzr, [x19]
	str	xzr, [x19, #8]
	str	xzr, [x19, #0x10]
	str	xzr, [x19, #0x14]
	mov	w8, #0x100
	str	w8, [x19]

	// ---- 1. sanity: otp_data key_len == 0x20 ----
	movz	x20, #0x0000
	movk	x20, #0xe000, lsl 16
	add	x20, x20, #0x2000		// &otp_data
	ldr	w8, [x20, #0x80]		// key_len
	cmp	w8, #0x20
	b.ne	abort_keylen

	// ---- 2. write KEY2 ----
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
	cbnz	w0, abort_write
	mov	w8, #0x101
	str	w8, [x19]

	// ---- 3. enable KEY2 ----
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
	cbnz	w0, abort_enable
	mov	w8, #0x102
	str	w8, [x19]

	// ---- 4. confirm read (diagnostic only; see NOTE above) ----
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

	// ---- 5. flash resigned set (sboot.bin last) ----
	mov	w8, #0x103
	str	w8, [x19]
	movz	x20, #0x0000
	movk	x20, #0xc520, lsl 16
	ldr	w22, [x20, #8]			// entry count
	add	x21, x20, #0x10			// first entry
flash_loop:
	cbz	w22, flash_done
	movz	x16, #0x74f0
	movk	x16, #0xf484, lsl 16		// blk_bwrite
	ldr	x0, [x21]			// src
	ldr	w1, [x21, #16]			// lun
	ldr	w2, [x21, #8]			// sector
	ldr	w3, [x21, #12]			// bytes
	blr	x16
	cbnz	w0, abort_flash
	add	x21, x21, #32
	sub	w22, w22, #1
	b	flash_loop

flash_done:
	movz	x19, #0x0000
	movk	x19, #0xe000, lsl 16
	add	x19, x19, #0x3000
	mov	w8, #0x104
	str	w8, [x19]
	b	do_reset

	// ---- abort paths: record reason, then reset (see NOTE above) ----
abort_keylen:
	mov	w8, #0			// reason 0 = key_len mismatch
	str	w8, [x19, #0x10]
	b	abort_mark
abort_write:
	mov	w8, #1			// reason 1 = write_key2 failed
	str	w8, [x19, #0x10]
	b	abort_mark
abort_enable:
	mov	w8, #2			// reason 2 = enable_key2 failed
	str	w8, [x19, #0x10]
	b	abort_mark
abort_flash:
	movz	x19, #0x0000
	movk	x19, #0xe000, lsl 16
	add	x19, x19, #0x3000
	str	w0, [x19, #0x14]		// flash error return
	mov	w8, #4			// reason 4 = flash failed (unrecoverable)
	str	w8, [x19, #0x10]
abort_mark:
	movz	x19, #0x0000
	movk	x19, #0xe000, lsl 16
	add	x19, x19, #0x3000
	mov	w8, #0x1ff
	str	w8, [x19]

	// ---- reset (INFORM3 = 0x12345601, warm reset) ----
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
1:	b	1b
