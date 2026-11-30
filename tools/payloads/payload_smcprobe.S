// Non-destructive OTP read-SMC probe (no fuse write).
//
// Issues SMC 0xC2001014 (SMC_OTP_CONTROL) with the *read* selectors only:
//   0x101  USE_ROM_SEC_BOOT_KEY read
//   0x112  ENABLE_ANTIRBK read
//   0x113  ENABLE_MODEL_ID read
// These are the read variants confirmed in LK's OTP wrapper (sboot.bin
// 0xf4818e34..); the program/write variants (0x2 / 0x14 / 0x15 / 0x16 / 0x17)
// are deliberately NOT used.  No OTP write is performed.
//
// Results (best-effort DRAM, stable across warm resets):
//   0xe0002000  return of 0x101 read
//   0xe0002004  return of 0x112 read
//   0xe0002008  return of 0x113 read
// 0 = success, 0xffffffff = error, or a read value in x0.
.text
.globl _start
_start:
	// results base; re-established after each SMC (EL3 may clobber scratch regs)
	movz	x19, #0x0000
	movk	x19, #0xe000, lsl 16
	add	x19, x19, #0x2000
	str	wzr, [x19]
	str	wzr, [x19, #4]
	str	wzr, [x19, #8]

	// ---- read 0x101 (USE_ROM_SEC_BOOT_KEY) ----
	movz	x0, #0x1014
	movk	x0, #0xc200, lsl 16
	mov	w1, #0x101
	mov	x2, #0
	mov	x3, #0
	smc	#0
	movz	x19, #0x0000
	movk	x19, #0xe000, lsl 16
	add	x19, x19, #0x2000
	str	w0, [x19]

	// ---- read 0x112 (ENABLE_ANTIRBK) ----
	movz	x0, #0x1014
	movk	x0, #0xc200, lsl 16
	mov	w1, #0x112
	mov	x2, #0
	mov	x3, #0
	smc	#0
	movz	x19, #0x0000
	movk	x19, #0xe000, lsl 16
	add	x19, x19, #0x2000
	str	w0, [x19, #4]

	// ---- read 0x113 (ENABLE_MODEL_ID) ----
	movz	x0, #0x1014
	movk	x0, #0xc200, lsl 16
	mov	w1, #0x113
	mov	x2, #0
	mov	x3, #0
	smc	#0
	movz	x19, #0x0000
	movk	x19, #0xe000, lsl 16
	add	x19, x19, #0x2000
	str	w0, [x19, #8]

	// arm INFORM3 = 0x12345601 and warm-reset back into Download Mode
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
