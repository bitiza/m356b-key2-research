// Minimal warm-reset payload: arm INFORM3 = 0x12345601 and reset.
// Used to re-arm a spent LOKE session after a host read (which does not reset).
// No other side effects; does not touch PARAM or staged DRAM.
.text
.globl _start
_start:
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
