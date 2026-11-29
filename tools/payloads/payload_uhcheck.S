// Read-only verification of the corrected layout (offset unit = 512B sectors).
//   sector 0x3F400 = UH    (32384 * 4096 / 512) -> expect "GREENTEA"
//   sector 0x30    = PIT   (6 * 4096 / 512)     -> expect 0x12349876
//   sector 0x18000 = PARAM (12288 * 4096 / 512)
// Results at 0xe0000000: [0]=marker, [4]=st_UH, [8]=UH[0], [0xc]=UH[4],
//   [0x10]=PIT magic, [0x14]=PARAM[0], [0x18]=st_PIT, [0x1c]=st_PARAM
.text
.globl _start
_start:
	movz	x9, #0x0000
	movk	x9, #0xe000, lsl #16
	mov	w8, #0x10ad
	str	w8, [x9]

	// UH: sector 0x3f400 -> 0xc5600000
	movz	x0, #0x0000
	movk	x0, #0xc560, lsl #16
	mov	w1, #0
	movz	w2, #0xf400
	movk	w2, #0x3, lsl #16
	mov	w3, #0x200
	movz	x16, #0x72f4
	movk	x16, #0xf484, lsl #16
	blr	x16
	movz	x9, #0x0000
	movk	x9, #0xe000, lsl #16
	str	w0, [x9, #4]
	movz	x10, #0x0000
	movk	x10, #0xc560, lsl #16
	ldr	w11, [x10]
	str	w11, [x9, #8]
	ldr	w11, [x10, #4]
	str	w11, [x9, #0xc]

	// PIT: sector 0x30 -> 0xc5700000
	movz	x0, #0x0000
	movk	x0, #0xc570, lsl #16
	mov	w1, #0
	mov	w2, #0x30
	mov	w3, #0x200
	movz	x16, #0x72f4
	movk	x16, #0xf484, lsl #16
	blr	x16
	movz	x9, #0x0000
	movk	x9, #0xe000, lsl #16
	str	w0, [x9, #0x18]
	movz	x10, #0x0000
	movk	x10, #0xc570, lsl #16
	ldr	w11, [x10]
	str	w11, [x9, #0x10]

	// PARAM: sector 0x18000 -> 0xc5701000
	movz	x0, #0x0000
	movk	x0, #0xc570, lsl #16
	add	x0, x0, #0x1000
	mov	w1, #0
	movz	w2, #0x8000
	movk	w2, #0x1, lsl #16
	mov	w3, #0x200
	movz	x16, #0x72f4
	movk	x16, #0xf484, lsl #16
	blr	x16
	movz	x9, #0x0000
	movk	x9, #0xe000, lsl #16
	str	w0, [x9, #0x1c]
	movz	x10, #0x0000
	movk	x10, #0xc570, lsl #16
	add	x10, x10, #0x1000
	ldr	w11, [x10]
	str	w11, [x9, #0x14]

	movz	w8, #0x3c00
	movk	w8, #0x1186, lsl #16
	ldr	w9, [x8]
	orr	w9, w9, #2
	str	w9, [x8]
1:	b	1b
