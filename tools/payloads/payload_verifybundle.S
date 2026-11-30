// payload_verifybundle.S -- verify a 74-chunk (38,797,312 byte) staged bundle
// in place, before the device resets.
//
// Generated for the SM-M356B DZE3 resigned BL set (12 images concatenated and
// zero-padded to 0x2500000), staged at 0xc5300000 by two write_matched
// requests.  For each 0x80000 chunk it computes FNV-1a64 and XORs the result
// with an embedded expected hash, accumulating all 74 terms into x9.  It then
// writes x9 eight times at 0xe0000000 + 0x20*k; all-zero means every chunk
// matched.  Hardware result on SM-M356B: all eight copies zero.
//
// The expected values are regenerated whenever the bundle changes; this file
// is the exact artifact that produced the hardware result in
// KEY2_FUSE_ANALYSIS.md section 42.
// Auto-generated: in-device verification of 74 staged 0x80000 chunks.
// XORs (computed FNV-1a64 ^ embedded expected hash) for every chunk into x9,
// then writes x9 eight times (0xe0000000 + 0x20*k).  All-zero => all match.
.text
.globl _start
_start:
	movz	x20, #0x0
	movk	x20, #0xe000, lsl 16
	movz	x9, #0x0
	movz	x4, #0x0
	movk	x4, #0xc530, lsl 16
	mov	x1, #0x80000
	movz	x2, #0x2325
	movk	x2, #0x8422, lsl 16
	movk	x2, #0x9ce4, lsl 32
	movk	x2, #0xcbf2, lsl 48
	movz	x3, #0x1b3
	movk	x3, #0x100, lsl 32
0:
	ldrb	w5, [x4], #1
	eor	x2, x2, x5
	mul	x2, x2, x3
	subs	x1, x1, #1
	b.ne	0b
	movz	x5, #0x7b4f
	movk	x5, #0x8c80, lsl 16
	movk	x5, #0x3f8e, lsl 32
	movk	x5, #0x18a1, lsl 48
	eor	x5, x2, x5
	eor	x9, x9, x5
	movz	x4, #0x0
	movk	x4, #0xc538, lsl 16
	mov	x1, #0x80000
	movz	x2, #0x2325
	movk	x2, #0x8422, lsl 16
	movk	x2, #0x9ce4, lsl 32
	movk	x2, #0xcbf2, lsl 48
	movz	x3, #0x1b3
	movk	x3, #0x100, lsl 32
1:
	ldrb	w5, [x4], #1
	eor	x2, x2, x5
	mul	x2, x2, x3
	subs	x1, x1, #1
	b.ne	1b
	movz	x5, #0x3885
	movk	x5, #0xbb23, lsl 16
	movk	x5, #0x4c9b, lsl 32
	movk	x5, #0x394f, lsl 48
	eor	x5, x2, x5
	eor	x9, x9, x5
	movz	x4, #0x0
	movk	x4, #0xc540, lsl 16
	mov	x1, #0x80000
	movz	x2, #0x2325
	movk	x2, #0x8422, lsl 16
	movk	x2, #0x9ce4, lsl 32
	movk	x2, #0xcbf2, lsl 48
	movz	x3, #0x1b3
	movk	x3, #0x100, lsl 32
2:
	ldrb	w5, [x4], #1
	eor	x2, x2, x5
	mul	x2, x2, x3
	subs	x1, x1, #1
	b.ne	2b
	movz	x5, #0x96d0
	movk	x5, #0x47d9, lsl 16
	movk	x5, #0x5920, lsl 32
	movk	x5, #0x95cc, lsl 48
	eor	x5, x2, x5
	eor	x9, x9, x5
	movz	x4, #0x0
	movk	x4, #0xc548, lsl 16
	mov	x1, #0x80000
	movz	x2, #0x2325
	movk	x2, #0x8422, lsl 16
	movk	x2, #0x9ce4, lsl 32
	movk	x2, #0xcbf2, lsl 48
	movz	x3, #0x1b3
	movk	x3, #0x100, lsl 32
3:
	ldrb	w5, [x4], #1
	eor	x2, x2, x5
	mul	x2, x2, x3
	subs	x1, x1, #1
	b.ne	3b
	movz	x5, #0x680a
	movk	x5, #0x878c, lsl 16
	movk	x5, #0x3ccd, lsl 32
	movk	x5, #0x245a, lsl 48
	eor	x5, x2, x5
	eor	x9, x9, x5
	movz	x4, #0x0
	movk	x4, #0xc550, lsl 16
	mov	x1, #0x80000
	movz	x2, #0x2325
	movk	x2, #0x8422, lsl 16
	movk	x2, #0x9ce4, lsl 32
	movk	x2, #0xcbf2, lsl 48
	movz	x3, #0x1b3
	movk	x3, #0x100, lsl 32
4:
	ldrb	w5, [x4], #1
	eor	x2, x2, x5
	mul	x2, x2, x3
	subs	x1, x1, #1
	b.ne	4b
	movz	x5, #0xc3c9
	movk	x5, #0x478a, lsl 16
	movk	x5, #0xc136, lsl 32
	movk	x5, #0x62bc, lsl 48
	eor	x5, x2, x5
	eor	x9, x9, x5
	movz	x4, #0x0
	movk	x4, #0xc558, lsl 16
	mov	x1, #0x80000
	movz	x2, #0x2325
	movk	x2, #0x8422, lsl 16
	movk	x2, #0x9ce4, lsl 32
	movk	x2, #0xcbf2, lsl 48
	movz	x3, #0x1b3
	movk	x3, #0x100, lsl 32
5:
	ldrb	w5, [x4], #1
	eor	x2, x2, x5
	mul	x2, x2, x3
	subs	x1, x1, #1
	b.ne	5b
	movz	x5, #0xdbe6
	movk	x5, #0x34a6, lsl 16
	movk	x5, #0x6887, lsl 32
	movk	x5, #0x5001, lsl 48
	eor	x5, x2, x5
	eor	x9, x9, x5
	movz	x4, #0x0
	movk	x4, #0xc560, lsl 16
	mov	x1, #0x80000
	movz	x2, #0x2325
	movk	x2, #0x8422, lsl 16
	movk	x2, #0x9ce4, lsl 32
	movk	x2, #0xcbf2, lsl 48
	movz	x3, #0x1b3
	movk	x3, #0x100, lsl 32
6:
	ldrb	w5, [x4], #1
	eor	x2, x2, x5
	mul	x2, x2, x3
	subs	x1, x1, #1
	b.ne	6b
	movz	x5, #0xc236
	movk	x5, #0x9fc0, lsl 16
	movk	x5, #0x52a0, lsl 32
	movk	x5, #0x2c3c, lsl 48
	eor	x5, x2, x5
	eor	x9, x9, x5
	movz	x4, #0x0
	movk	x4, #0xc568, lsl 16
	mov	x1, #0x80000
	movz	x2, #0x2325
	movk	x2, #0x8422, lsl 16
	movk	x2, #0x9ce4, lsl 32
	movk	x2, #0xcbf2, lsl 48
	movz	x3, #0x1b3
	movk	x3, #0x100, lsl 32
7:
	ldrb	w5, [x4], #1
	eor	x2, x2, x5
	mul	x2, x2, x3
	subs	x1, x1, #1
	b.ne	7b
	movz	x5, #0x2325
	movk	x5, #0x90c2, lsl 16
	movk	x5, #0xbff5, lsl 32
	movk	x5, #0xfc31, lsl 48
	eor	x5, x2, x5
	eor	x9, x9, x5
	movz	x4, #0x0
	movk	x4, #0xc570, lsl 16
	mov	x1, #0x80000
	movz	x2, #0x2325
	movk	x2, #0x8422, lsl 16
	movk	x2, #0x9ce4, lsl 32
	movk	x2, #0xcbf2, lsl 48
	movz	x3, #0x1b3
	movk	x3, #0x100, lsl 32
8:
	ldrb	w5, [x4], #1
	eor	x2, x2, x5
	mul	x2, x2, x3
	subs	x1, x1, #1
	b.ne	8b
	movz	x5, #0x2325
	movk	x5, #0x90c2, lsl 16
	movk	x5, #0xbff5, lsl 32
	movk	x5, #0xfc31, lsl 48
	eor	x5, x2, x5
	eor	x9, x9, x5
	movz	x4, #0x0
	movk	x4, #0xc578, lsl 16
	mov	x1, #0x80000
	movz	x2, #0x2325
	movk	x2, #0x8422, lsl 16
	movk	x2, #0x9ce4, lsl 32
	movk	x2, #0xcbf2, lsl 48
	movz	x3, #0x1b3
	movk	x3, #0x100, lsl 32
9:
	ldrb	w5, [x4], #1
	eor	x2, x2, x5
	mul	x2, x2, x3
	subs	x1, x1, #1
	b.ne	9b
	movz	x5, #0x240b
	movk	x5, #0xb14d, lsl 16
	movk	x5, #0xbe5, lsl 32
	movk	x5, #0x9506, lsl 48
	eor	x5, x2, x5
	eor	x9, x9, x5
	movz	x4, #0x0
	movk	x4, #0xc580, lsl 16
	mov	x1, #0x80000
	movz	x2, #0x2325
	movk	x2, #0x8422, lsl 16
	movk	x2, #0x9ce4, lsl 32
	movk	x2, #0xcbf2, lsl 48
	movz	x3, #0x1b3
	movk	x3, #0x100, lsl 32
10:
	ldrb	w5, [x4], #1
	eor	x2, x2, x5
	mul	x2, x2, x3
	subs	x1, x1, #1
	b.ne	10b
	movz	x5, #0x4e77
	movk	x5, #0x6832, lsl 16
	movk	x5, #0x2ede, lsl 32
	movk	x5, #0x14c2, lsl 48
	eor	x5, x2, x5
	eor	x9, x9, x5
	movz	x4, #0x0
	movk	x4, #0xc588, lsl 16
	mov	x1, #0x80000
	movz	x2, #0x2325
	movk	x2, #0x8422, lsl 16
	movk	x2, #0x9ce4, lsl 32
	movk	x2, #0xcbf2, lsl 48
	movz	x3, #0x1b3
	movk	x3, #0x100, lsl 32
11:
	ldrb	w5, [x4], #1
	eor	x2, x2, x5
	mul	x2, x2, x3
	subs	x1, x1, #1
	b.ne	11b
	movz	x5, #0xf4da
	movk	x5, #0xf17f, lsl 16
	movk	x5, #0x52c7, lsl 32
	movk	x5, #0x6299, lsl 48
	eor	x5, x2, x5
	eor	x9, x9, x5
	movz	x4, #0x0
	movk	x4, #0xc590, lsl 16
	mov	x1, #0x80000
	movz	x2, #0x2325
	movk	x2, #0x8422, lsl 16
	movk	x2, #0x9ce4, lsl 32
	movk	x2, #0xcbf2, lsl 48
	movz	x3, #0x1b3
	movk	x3, #0x100, lsl 32
12:
	ldrb	w5, [x4], #1
	eor	x2, x2, x5
	mul	x2, x2, x3
	subs	x1, x1, #1
	b.ne	12b
	movz	x5, #0x2325
	movk	x5, #0x90c2, lsl 16
	movk	x5, #0xbff5, lsl 32
	movk	x5, #0xfc31, lsl 48
	eor	x5, x2, x5
	eor	x9, x9, x5
	movz	x4, #0x0
	movk	x4, #0xc598, lsl 16
	mov	x1, #0x80000
	movz	x2, #0x2325
	movk	x2, #0x8422, lsl 16
	movk	x2, #0x9ce4, lsl 32
	movk	x2, #0xcbf2, lsl 48
	movz	x3, #0x1b3
	movk	x3, #0x100, lsl 32
13:
	ldrb	w5, [x4], #1
	eor	x2, x2, x5
	mul	x2, x2, x3
	subs	x1, x1, #1
	b.ne	13b
	movz	x5, #0x2325
	movk	x5, #0x90c2, lsl 16
	movk	x5, #0xbff5, lsl 32
	movk	x5, #0xfc31, lsl 48
	eor	x5, x2, x5
	eor	x9, x9, x5
	movz	x4, #0x0
	movk	x4, #0xc5a0, lsl 16
	mov	x1, #0x80000
	movz	x2, #0x2325
	movk	x2, #0x8422, lsl 16
	movk	x2, #0x9ce4, lsl 32
	movk	x2, #0xcbf2, lsl 48
	movz	x3, #0x1b3
	movk	x3, #0x100, lsl 32
14:
	ldrb	w5, [x4], #1
	eor	x2, x2, x5
	mul	x2, x2, x3
	subs	x1, x1, #1
	b.ne	14b
	movz	x5, #0x2325
	movk	x5, #0x90c2, lsl 16
	movk	x5, #0xbff5, lsl 32
	movk	x5, #0xfc31, lsl 48
	eor	x5, x2, x5
	eor	x9, x9, x5
	movz	x4, #0x0
	movk	x4, #0xc5a8, lsl 16
	mov	x1, #0x80000
	movz	x2, #0x2325
	movk	x2, #0x8422, lsl 16
	movk	x2, #0x9ce4, lsl 32
	movk	x2, #0xcbf2, lsl 48
	movz	x3, #0x1b3
	movk	x3, #0x100, lsl 32
15:
	ldrb	w5, [x4], #1
	eor	x2, x2, x5
	mul	x2, x2, x3
	subs	x1, x1, #1
	b.ne	15b
	movz	x5, #0xdfda
	movk	x5, #0x3b8b, lsl 16
	movk	x5, #0x1788, lsl 32
	movk	x5, #0x7b43, lsl 48
	eor	x5, x2, x5
	eor	x9, x9, x5
	movz	x4, #0x0
	movk	x4, #0xc5b0, lsl 16
	mov	x1, #0x80000
	movz	x2, #0x2325
	movk	x2, #0x8422, lsl 16
	movk	x2, #0x9ce4, lsl 32
	movk	x2, #0xcbf2, lsl 48
	movz	x3, #0x1b3
	movk	x3, #0x100, lsl 32
16:
	ldrb	w5, [x4], #1
	eor	x2, x2, x5
	mul	x2, x2, x3
	subs	x1, x1, #1
	b.ne	16b
	movz	x5, #0x59f1
	movk	x5, #0x7bb9, lsl 16
	movk	x5, #0x7f67, lsl 32
	movk	x5, #0xcc55, lsl 48
	eor	x5, x2, x5
	eor	x9, x9, x5
	movz	x4, #0x0
	movk	x4, #0xc5b8, lsl 16
	mov	x1, #0x80000
	movz	x2, #0x2325
	movk	x2, #0x8422, lsl 16
	movk	x2, #0x9ce4, lsl 32
	movk	x2, #0xcbf2, lsl 48
	movz	x3, #0x1b3
	movk	x3, #0x100, lsl 32
17:
	ldrb	w5, [x4], #1
	eor	x2, x2, x5
	mul	x2, x2, x3
	subs	x1, x1, #1
	b.ne	17b
	movz	x5, #0xf38d
	movk	x5, #0xf96a, lsl 16
	movk	x5, #0x5f23, lsl 32
	movk	x5, #0x31de, lsl 48
	eor	x5, x2, x5
	eor	x9, x9, x5
	movz	x4, #0x0
	movk	x4, #0xc5c0, lsl 16
	mov	x1, #0x80000
	movz	x2, #0x2325
	movk	x2, #0x8422, lsl 16
	movk	x2, #0x9ce4, lsl 32
	movk	x2, #0xcbf2, lsl 48
	movz	x3, #0x1b3
	movk	x3, #0x100, lsl 32
18:
	ldrb	w5, [x4], #1
	eor	x2, x2, x5
	mul	x2, x2, x3
	subs	x1, x1, #1
	b.ne	18b
	movz	x5, #0x79a5
	movk	x5, #0x2801, lsl 16
	movk	x5, #0xae8, lsl 32
	movk	x5, #0xbedd, lsl 48
	eor	x5, x2, x5
	eor	x9, x9, x5
	movz	x4, #0x0
	movk	x4, #0xc5c8, lsl 16
	mov	x1, #0x80000
	movz	x2, #0x2325
	movk	x2, #0x8422, lsl 16
	movk	x2, #0x9ce4, lsl 32
	movk	x2, #0xcbf2, lsl 48
	movz	x3, #0x1b3
	movk	x3, #0x100, lsl 32
19:
	ldrb	w5, [x4], #1
	eor	x2, x2, x5
	mul	x2, x2, x3
	subs	x1, x1, #1
	b.ne	19b
	movz	x5, #0x2325
	movk	x5, #0x90c2, lsl 16
	movk	x5, #0xbff5, lsl 32
	movk	x5, #0xfc31, lsl 48
	eor	x5, x2, x5
	eor	x9, x9, x5
	movz	x4, #0x0
	movk	x4, #0xc5d0, lsl 16
	mov	x1, #0x80000
	movz	x2, #0x2325
	movk	x2, #0x8422, lsl 16
	movk	x2, #0x9ce4, lsl 32
	movk	x2, #0xcbf2, lsl 48
	movz	x3, #0x1b3
	movk	x3, #0x100, lsl 32
20:
	ldrb	w5, [x4], #1
	eor	x2, x2, x5
	mul	x2, x2, x3
	subs	x1, x1, #1
	b.ne	20b
	movz	x5, #0x2325
	movk	x5, #0x90c2, lsl 16
	movk	x5, #0xbff5, lsl 32
	movk	x5, #0xfc31, lsl 48
	eor	x5, x2, x5
	eor	x9, x9, x5
	movz	x4, #0x0
	movk	x4, #0xc5d8, lsl 16
	mov	x1, #0x80000
	movz	x2, #0x2325
	movk	x2, #0x8422, lsl 16
	movk	x2, #0x9ce4, lsl 32
	movk	x2, #0xcbf2, lsl 48
	movz	x3, #0x1b3
	movk	x3, #0x100, lsl 32
21:
	ldrb	w5, [x4], #1
	eor	x2, x2, x5
	mul	x2, x2, x3
	subs	x1, x1, #1
	b.ne	21b
	movz	x5, #0x2325
	movk	x5, #0x90c2, lsl 16
	movk	x5, #0xbff5, lsl 32
	movk	x5, #0xfc31, lsl 48
	eor	x5, x2, x5
	eor	x9, x9, x5
	movz	x4, #0x0
	movk	x4, #0xc5e0, lsl 16
	mov	x1, #0x80000
	movz	x2, #0x2325
	movk	x2, #0x8422, lsl 16
	movk	x2, #0x9ce4, lsl 32
	movk	x2, #0xcbf2, lsl 48
	movz	x3, #0x1b3
	movk	x3, #0x100, lsl 32
22:
	ldrb	w5, [x4], #1
	eor	x2, x2, x5
	mul	x2, x2, x3
	subs	x1, x1, #1
	b.ne	22b
	movz	x5, #0x2325
	movk	x5, #0x90c2, lsl 16
	movk	x5, #0xbff5, lsl 32
	movk	x5, #0xfc31, lsl 48
	eor	x5, x2, x5
	eor	x9, x9, x5
	movz	x4, #0x0
	movk	x4, #0xc5e8, lsl 16
	mov	x1, #0x80000
	movz	x2, #0x2325
	movk	x2, #0x8422, lsl 16
	movk	x2, #0x9ce4, lsl 32
	movk	x2, #0xcbf2, lsl 48
	movz	x3, #0x1b3
	movk	x3, #0x100, lsl 32
23:
	ldrb	w5, [x4], #1
	eor	x2, x2, x5
	mul	x2, x2, x3
	subs	x1, x1, #1
	b.ne	23b
	movz	x5, #0x2325
	movk	x5, #0x90c2, lsl 16
	movk	x5, #0xbff5, lsl 32
	movk	x5, #0xfc31, lsl 48
	eor	x5, x2, x5
	eor	x9, x9, x5
	movz	x4, #0x0
	movk	x4, #0xc5f0, lsl 16
	mov	x1, #0x80000
	movz	x2, #0x2325
	movk	x2, #0x8422, lsl 16
	movk	x2, #0x9ce4, lsl 32
	movk	x2, #0xcbf2, lsl 48
	movz	x3, #0x1b3
	movk	x3, #0x100, lsl 32
24:
	ldrb	w5, [x4], #1
	eor	x2, x2, x5
	mul	x2, x2, x3
	subs	x1, x1, #1
	b.ne	24b
	movz	x5, #0x2325
	movk	x5, #0x90c2, lsl 16
	movk	x5, #0xbff5, lsl 32
	movk	x5, #0xfc31, lsl 48
	eor	x5, x2, x5
	eor	x9, x9, x5
	movz	x4, #0x0
	movk	x4, #0xc5f8, lsl 16
	mov	x1, #0x80000
	movz	x2, #0x2325
	movk	x2, #0x8422, lsl 16
	movk	x2, #0x9ce4, lsl 32
	movk	x2, #0xcbf2, lsl 48
	movz	x3, #0x1b3
	movk	x3, #0x100, lsl 32
25:
	ldrb	w5, [x4], #1
	eor	x2, x2, x5
	mul	x2, x2, x3
	subs	x1, x1, #1
	b.ne	25b
	movz	x5, #0x2325
	movk	x5, #0x90c2, lsl 16
	movk	x5, #0xbff5, lsl 32
	movk	x5, #0xfc31, lsl 48
	eor	x5, x2, x5
	eor	x9, x9, x5
	movz	x4, #0x0
	movk	x4, #0xc600, lsl 16
	mov	x1, #0x80000
	movz	x2, #0x2325
	movk	x2, #0x8422, lsl 16
	movk	x2, #0x9ce4, lsl 32
	movk	x2, #0xcbf2, lsl 48
	movz	x3, #0x1b3
	movk	x3, #0x100, lsl 32
26:
	ldrb	w5, [x4], #1
	eor	x2, x2, x5
	mul	x2, x2, x3
	subs	x1, x1, #1
	b.ne	26b
	movz	x5, #0x2325
	movk	x5, #0x90c2, lsl 16
	movk	x5, #0xbff5, lsl 32
	movk	x5, #0xfc31, lsl 48
	eor	x5, x2, x5
	eor	x9, x9, x5
	movz	x4, #0x0
	movk	x4, #0xc608, lsl 16
	mov	x1, #0x80000
	movz	x2, #0x2325
	movk	x2, #0x8422, lsl 16
	movk	x2, #0x9ce4, lsl 32
	movk	x2, #0xcbf2, lsl 48
	movz	x3, #0x1b3
	movk	x3, #0x100, lsl 32
27:
	ldrb	w5, [x4], #1
	eor	x2, x2, x5
	mul	x2, x2, x3
	subs	x1, x1, #1
	b.ne	27b
	movz	x5, #0x2325
	movk	x5, #0x90c2, lsl 16
	movk	x5, #0xbff5, lsl 32
	movk	x5, #0xfc31, lsl 48
	eor	x5, x2, x5
	eor	x9, x9, x5
	movz	x4, #0x0
	movk	x4, #0xc610, lsl 16
	mov	x1, #0x80000
	movz	x2, #0x2325
	movk	x2, #0x8422, lsl 16
	movk	x2, #0x9ce4, lsl 32
	movk	x2, #0xcbf2, lsl 48
	movz	x3, #0x1b3
	movk	x3, #0x100, lsl 32
28:
	ldrb	w5, [x4], #1
	eor	x2, x2, x5
	mul	x2, x2, x3
	subs	x1, x1, #1
	b.ne	28b
	movz	x5, #0x2325
	movk	x5, #0x90c2, lsl 16
	movk	x5, #0xbff5, lsl 32
	movk	x5, #0xfc31, lsl 48
	eor	x5, x2, x5
	eor	x9, x9, x5
	movz	x4, #0x0
	movk	x4, #0xc618, lsl 16
	mov	x1, #0x80000
	movz	x2, #0x2325
	movk	x2, #0x8422, lsl 16
	movk	x2, #0x9ce4, lsl 32
	movk	x2, #0xcbf2, lsl 48
	movz	x3, #0x1b3
	movk	x3, #0x100, lsl 32
29:
	ldrb	w5, [x4], #1
	eor	x2, x2, x5
	mul	x2, x2, x3
	subs	x1, x1, #1
	b.ne	29b
	movz	x5, #0x2325
	movk	x5, #0x90c2, lsl 16
	movk	x5, #0xbff5, lsl 32
	movk	x5, #0xfc31, lsl 48
	eor	x5, x2, x5
	eor	x9, x9, x5
	movz	x4, #0x0
	movk	x4, #0xc620, lsl 16
	mov	x1, #0x80000
	movz	x2, #0x2325
	movk	x2, #0x8422, lsl 16
	movk	x2, #0x9ce4, lsl 32
	movk	x2, #0xcbf2, lsl 48
	movz	x3, #0x1b3
	movk	x3, #0x100, lsl 32
30:
	ldrb	w5, [x4], #1
	eor	x2, x2, x5
	mul	x2, x2, x3
	subs	x1, x1, #1
	b.ne	30b
	movz	x5, #0x2325
	movk	x5, #0x90c2, lsl 16
	movk	x5, #0xbff5, lsl 32
	movk	x5, #0xfc31, lsl 48
	eor	x5, x2, x5
	eor	x9, x9, x5
	movz	x4, #0x0
	movk	x4, #0xc628, lsl 16
	mov	x1, #0x80000
	movz	x2, #0x2325
	movk	x2, #0x8422, lsl 16
	movk	x2, #0x9ce4, lsl 32
	movk	x2, #0xcbf2, lsl 48
	movz	x3, #0x1b3
	movk	x3, #0x100, lsl 32
31:
	ldrb	w5, [x4], #1
	eor	x2, x2, x5
	mul	x2, x2, x3
	subs	x1, x1, #1
	b.ne	31b
	movz	x5, #0xc606
	movk	x5, #0x5aa, lsl 16
	movk	x5, #0x3080, lsl 32
	movk	x5, #0x3f93, lsl 48
	eor	x5, x2, x5
	eor	x9, x9, x5
	movz	x4, #0x0
	movk	x4, #0xc630, lsl 16
	mov	x1, #0x80000
	movz	x2, #0x2325
	movk	x2, #0x8422, lsl 16
	movk	x2, #0x9ce4, lsl 32
	movk	x2, #0xcbf2, lsl 48
	movz	x3, #0x1b3
	movk	x3, #0x100, lsl 32
32:
	ldrb	w5, [x4], #1
	eor	x2, x2, x5
	mul	x2, x2, x3
	subs	x1, x1, #1
	b.ne	32b
	movz	x5, #0x9efb
	movk	x5, #0x3ae9, lsl 16
	movk	x5, #0xf053, lsl 32
	movk	x5, #0xea86, lsl 48
	eor	x5, x2, x5
	eor	x9, x9, x5
	movz	x4, #0x0
	movk	x4, #0xc638, lsl 16
	mov	x1, #0x80000
	movz	x2, #0x2325
	movk	x2, #0x8422, lsl 16
	movk	x2, #0x9ce4, lsl 32
	movk	x2, #0xcbf2, lsl 48
	movz	x3, #0x1b3
	movk	x3, #0x100, lsl 32
33:
	ldrb	w5, [x4], #1
	eor	x2, x2, x5
	mul	x2, x2, x3
	subs	x1, x1, #1
	b.ne	33b
	movz	x5, #0x9ea0
	movk	x5, #0x7e31, lsl 16
	movk	x5, #0xb329, lsl 32
	movk	x5, #0x6119, lsl 48
	eor	x5, x2, x5
	eor	x9, x9, x5
	movz	x4, #0x0
	movk	x4, #0xc640, lsl 16
	mov	x1, #0x80000
	movz	x2, #0x2325
	movk	x2, #0x8422, lsl 16
	movk	x2, #0x9ce4, lsl 32
	movk	x2, #0xcbf2, lsl 48
	movz	x3, #0x1b3
	movk	x3, #0x100, lsl 32
34:
	ldrb	w5, [x4], #1
	eor	x2, x2, x5
	mul	x2, x2, x3
	subs	x1, x1, #1
	b.ne	34b
	movz	x5, #0xdbd2
	movk	x5, #0x7d4b, lsl 16
	movk	x5, #0x7de0, lsl 32
	movk	x5, #0xbe18, lsl 48
	eor	x5, x2, x5
	eor	x9, x9, x5
	movz	x4, #0x0
	movk	x4, #0xc648, lsl 16
	mov	x1, #0x80000
	movz	x2, #0x2325
	movk	x2, #0x8422, lsl 16
	movk	x2, #0x9ce4, lsl 32
	movk	x2, #0xcbf2, lsl 48
	movz	x3, #0x1b3
	movk	x3, #0x100, lsl 32
35:
	ldrb	w5, [x4], #1
	eor	x2, x2, x5
	mul	x2, x2, x3
	subs	x1, x1, #1
	b.ne	35b
	movz	x5, #0x2bc9
	movk	x5, #0xc047, lsl 16
	movk	x5, #0x5416, lsl 32
	movk	x5, #0x1ab0, lsl 48
	eor	x5, x2, x5
	eor	x9, x9, x5
	movz	x4, #0x0
	movk	x4, #0xc650, lsl 16
	mov	x1, #0x80000
	movz	x2, #0x2325
	movk	x2, #0x8422, lsl 16
	movk	x2, #0x9ce4, lsl 32
	movk	x2, #0xcbf2, lsl 48
	movz	x3, #0x1b3
	movk	x3, #0x100, lsl 32
36:
	ldrb	w5, [x4], #1
	eor	x2, x2, x5
	mul	x2, x2, x3
	subs	x1, x1, #1
	b.ne	36b
	movz	x5, #0x6a61
	movk	x5, #0x872f, lsl 16
	movk	x5, #0x56d6, lsl 32
	movk	x5, #0x9ce6, lsl 48
	eor	x5, x2, x5
	eor	x9, x9, x5
	movz	x4, #0x0
	movk	x4, #0xc658, lsl 16
	mov	x1, #0x80000
	movz	x2, #0x2325
	movk	x2, #0x8422, lsl 16
	movk	x2, #0x9ce4, lsl 32
	movk	x2, #0xcbf2, lsl 48
	movz	x3, #0x1b3
	movk	x3, #0x100, lsl 32
37:
	ldrb	w5, [x4], #1
	eor	x2, x2, x5
	mul	x2, x2, x3
	subs	x1, x1, #1
	b.ne	37b
	movz	x5, #0x9fad
	movk	x5, #0xf5cc, lsl 16
	movk	x5, #0xa12b, lsl 32
	movk	x5, #0x1c55, lsl 48
	eor	x5, x2, x5
	eor	x9, x9, x5
	movz	x4, #0x0
	movk	x4, #0xc660, lsl 16
	mov	x1, #0x80000
	movz	x2, #0x2325
	movk	x2, #0x8422, lsl 16
	movk	x2, #0x9ce4, lsl 32
	movk	x2, #0xcbf2, lsl 48
	movz	x3, #0x1b3
	movk	x3, #0x100, lsl 32
38:
	ldrb	w5, [x4], #1
	eor	x2, x2, x5
	mul	x2, x2, x3
	subs	x1, x1, #1
	b.ne	38b
	movz	x5, #0xfcf
	movk	x5, #0x7f0c, lsl 16
	movk	x5, #0x3f63, lsl 32
	movk	x5, #0xb54f, lsl 48
	eor	x5, x2, x5
	eor	x9, x9, x5
	movz	x4, #0x0
	movk	x4, #0xc668, lsl 16
	mov	x1, #0x80000
	movz	x2, #0x2325
	movk	x2, #0x8422, lsl 16
	movk	x2, #0x9ce4, lsl 32
	movk	x2, #0xcbf2, lsl 48
	movz	x3, #0x1b3
	movk	x3, #0x100, lsl 32
39:
	ldrb	w5, [x4], #1
	eor	x2, x2, x5
	mul	x2, x2, x3
	subs	x1, x1, #1
	b.ne	39b
	movz	x5, #0x2325
	movk	x5, #0x90c2, lsl 16
	movk	x5, #0xbff5, lsl 32
	movk	x5, #0xfc31, lsl 48
	eor	x5, x2, x5
	eor	x9, x9, x5
	movz	x4, #0x0
	movk	x4, #0xc670, lsl 16
	mov	x1, #0x80000
	movz	x2, #0x2325
	movk	x2, #0x8422, lsl 16
	movk	x2, #0x9ce4, lsl 32
	movk	x2, #0xcbf2, lsl 48
	movz	x3, #0x1b3
	movk	x3, #0x100, lsl 32
40:
	ldrb	w5, [x4], #1
	eor	x2, x2, x5
	mul	x2, x2, x3
	subs	x1, x1, #1
	b.ne	40b
	movz	x5, #0x2325
	movk	x5, #0x90c2, lsl 16
	movk	x5, #0xbff5, lsl 32
	movk	x5, #0xfc31, lsl 48
	eor	x5, x2, x5
	eor	x9, x9, x5
	movz	x4, #0x0
	movk	x4, #0xc678, lsl 16
	mov	x1, #0x80000
	movz	x2, #0x2325
	movk	x2, #0x8422, lsl 16
	movk	x2, #0x9ce4, lsl 32
	movk	x2, #0xcbf2, lsl 48
	movz	x3, #0x1b3
	movk	x3, #0x100, lsl 32
41:
	ldrb	w5, [x4], #1
	eor	x2, x2, x5
	mul	x2, x2, x3
	subs	x1, x1, #1
	b.ne	41b
	movz	x5, #0x2325
	movk	x5, #0x90c2, lsl 16
	movk	x5, #0xbff5, lsl 32
	movk	x5, #0xfc31, lsl 48
	eor	x5, x2, x5
	eor	x9, x9, x5
	movz	x4, #0x0
	movk	x4, #0xc680, lsl 16
	mov	x1, #0x80000
	movz	x2, #0x2325
	movk	x2, #0x8422, lsl 16
	movk	x2, #0x9ce4, lsl 32
	movk	x2, #0xcbf2, lsl 48
	movz	x3, #0x1b3
	movk	x3, #0x100, lsl 32
42:
	ldrb	w5, [x4], #1
	eor	x2, x2, x5
	mul	x2, x2, x3
	subs	x1, x1, #1
	b.ne	42b
	movz	x5, #0x9afd
	movk	x5, #0xa6ee, lsl 16
	movk	x5, #0xa821, lsl 32
	movk	x5, #0x23ff, lsl 48
	eor	x5, x2, x5
	eor	x9, x9, x5
	movz	x4, #0x0
	movk	x4, #0xc688, lsl 16
	mov	x1, #0x80000
	movz	x2, #0x2325
	movk	x2, #0x8422, lsl 16
	movk	x2, #0x9ce4, lsl 32
	movk	x2, #0xcbf2, lsl 48
	movz	x3, #0x1b3
	movk	x3, #0x100, lsl 32
43:
	ldrb	w5, [x4], #1
	eor	x2, x2, x5
	mul	x2, x2, x3
	subs	x1, x1, #1
	b.ne	43b
	movz	x5, #0xc67b
	movk	x5, #0x5ca6, lsl 16
	movk	x5, #0x41fd, lsl 32
	movk	x5, #0x5740, lsl 48
	eor	x5, x2, x5
	eor	x9, x9, x5
	movz	x4, #0x0
	movk	x4, #0xc690, lsl 16
	mov	x1, #0x80000
	movz	x2, #0x2325
	movk	x2, #0x8422, lsl 16
	movk	x2, #0x9ce4, lsl 32
	movk	x2, #0xcbf2, lsl 48
	movz	x3, #0x1b3
	movk	x3, #0x100, lsl 32
44:
	ldrb	w5, [x4], #1
	eor	x2, x2, x5
	mul	x2, x2, x3
	subs	x1, x1, #1
	b.ne	44b
	movz	x5, #0x8dc8
	movk	x5, #0xeaee, lsl 16
	movk	x5, #0xed41, lsl 32
	movk	x5, #0x5304, lsl 48
	eor	x5, x2, x5
	eor	x9, x9, x5
	movz	x4, #0x0
	movk	x4, #0xc698, lsl 16
	mov	x1, #0x80000
	movz	x2, #0x2325
	movk	x2, #0x8422, lsl 16
	movk	x2, #0x9ce4, lsl 32
	movk	x2, #0xcbf2, lsl 48
	movz	x3, #0x1b3
	movk	x3, #0x100, lsl 32
45:
	ldrb	w5, [x4], #1
	eor	x2, x2, x5
	mul	x2, x2, x3
	subs	x1, x1, #1
	b.ne	45b
	movz	x5, #0x2325
	movk	x5, #0x90c2, lsl 16
	movk	x5, #0xbff5, lsl 32
	movk	x5, #0xfc31, lsl 48
	eor	x5, x2, x5
	eor	x9, x9, x5
	movz	x4, #0x0
	movk	x4, #0xc6a0, lsl 16
	mov	x1, #0x80000
	movz	x2, #0x2325
	movk	x2, #0x8422, lsl 16
	movk	x2, #0x9ce4, lsl 32
	movk	x2, #0xcbf2, lsl 48
	movz	x3, #0x1b3
	movk	x3, #0x100, lsl 32
46:
	ldrb	w5, [x4], #1
	eor	x2, x2, x5
	mul	x2, x2, x3
	subs	x1, x1, #1
	b.ne	46b
	movz	x5, #0x91a5
	movk	x5, #0xec31, lsl 16
	movk	x5, #0x6fe5, lsl 32
	movk	x5, #0x1cc1, lsl 48
	eor	x5, x2, x5
	eor	x9, x9, x5
	movz	x4, #0x0
	movk	x4, #0xc6a8, lsl 16
	mov	x1, #0x80000
	movz	x2, #0x2325
	movk	x2, #0x8422, lsl 16
	movk	x2, #0x9ce4, lsl 32
	movk	x2, #0xcbf2, lsl 48
	movz	x3, #0x1b3
	movk	x3, #0x100, lsl 32
47:
	ldrb	w5, [x4], #1
	eor	x2, x2, x5
	mul	x2, x2, x3
	subs	x1, x1, #1
	b.ne	47b
	movz	x5, #0x4892
	movk	x5, #0x57b3, lsl 16
	movk	x5, #0x41fa, lsl 32
	movk	x5, #0xcd01, lsl 48
	eor	x5, x2, x5
	eor	x9, x9, x5
	movz	x4, #0x0
	movk	x4, #0xc6b0, lsl 16
	mov	x1, #0x80000
	movz	x2, #0x2325
	movk	x2, #0x8422, lsl 16
	movk	x2, #0x9ce4, lsl 32
	movk	x2, #0xcbf2, lsl 48
	movz	x3, #0x1b3
	movk	x3, #0x100, lsl 32
48:
	ldrb	w5, [x4], #1
	eor	x2, x2, x5
	mul	x2, x2, x3
	subs	x1, x1, #1
	b.ne	48b
	movz	x5, #0x2325
	movk	x5, #0x90c2, lsl 16
	movk	x5, #0xbff5, lsl 32
	movk	x5, #0xfc31, lsl 48
	eor	x5, x2, x5
	eor	x9, x9, x5
	movz	x4, #0x0
	movk	x4, #0xc6b8, lsl 16
	mov	x1, #0x80000
	movz	x2, #0x2325
	movk	x2, #0x8422, lsl 16
	movk	x2, #0x9ce4, lsl 32
	movk	x2, #0xcbf2, lsl 48
	movz	x3, #0x1b3
	movk	x3, #0x100, lsl 32
49:
	ldrb	w5, [x4], #1
	eor	x2, x2, x5
	mul	x2, x2, x3
	subs	x1, x1, #1
	b.ne	49b
	movz	x5, #0x2325
	movk	x5, #0x90c2, lsl 16
	movk	x5, #0xbff5, lsl 32
	movk	x5, #0xfc31, lsl 48
	eor	x5, x2, x5
	eor	x9, x9, x5
	movz	x4, #0x0
	movk	x4, #0xc6c0, lsl 16
	mov	x1, #0x80000
	movz	x2, #0x2325
	movk	x2, #0x8422, lsl 16
	movk	x2, #0x9ce4, lsl 32
	movk	x2, #0xcbf2, lsl 48
	movz	x3, #0x1b3
	movk	x3, #0x100, lsl 32
50:
	ldrb	w5, [x4], #1
	eor	x2, x2, x5
	mul	x2, x2, x3
	subs	x1, x1, #1
	b.ne	50b
	movz	x5, #0x2325
	movk	x5, #0x90c2, lsl 16
	movk	x5, #0xbff5, lsl 32
	movk	x5, #0xfc31, lsl 48
	eor	x5, x2, x5
	eor	x9, x9, x5
	movz	x4, #0x0
	movk	x4, #0xc6c8, lsl 16
	mov	x1, #0x80000
	movz	x2, #0x2325
	movk	x2, #0x8422, lsl 16
	movk	x2, #0x9ce4, lsl 32
	movk	x2, #0xcbf2, lsl 48
	movz	x3, #0x1b3
	movk	x3, #0x100, lsl 32
51:
	ldrb	w5, [x4], #1
	eor	x2, x2, x5
	mul	x2, x2, x3
	subs	x1, x1, #1
	b.ne	51b
	movz	x5, #0x2325
	movk	x5, #0x90c2, lsl 16
	movk	x5, #0xbff5, lsl 32
	movk	x5, #0xfc31, lsl 48
	eor	x5, x2, x5
	eor	x9, x9, x5
	movz	x4, #0x0
	movk	x4, #0xc6d0, lsl 16
	mov	x1, #0x80000
	movz	x2, #0x2325
	movk	x2, #0x8422, lsl 16
	movk	x2, #0x9ce4, lsl 32
	movk	x2, #0xcbf2, lsl 48
	movz	x3, #0x1b3
	movk	x3, #0x100, lsl 32
52:
	ldrb	w5, [x4], #1
	eor	x2, x2, x5
	mul	x2, x2, x3
	subs	x1, x1, #1
	b.ne	52b
	movz	x5, #0x2325
	movk	x5, #0x90c2, lsl 16
	movk	x5, #0xbff5, lsl 32
	movk	x5, #0xfc31, lsl 48
	eor	x5, x2, x5
	eor	x9, x9, x5
	movz	x4, #0x0
	movk	x4, #0xc6d8, lsl 16
	mov	x1, #0x80000
	movz	x2, #0x2325
	movk	x2, #0x8422, lsl 16
	movk	x2, #0x9ce4, lsl 32
	movk	x2, #0xcbf2, lsl 48
	movz	x3, #0x1b3
	movk	x3, #0x100, lsl 32
53:
	ldrb	w5, [x4], #1
	eor	x2, x2, x5
	mul	x2, x2, x3
	subs	x1, x1, #1
	b.ne	53b
	movz	x5, #0x2325
	movk	x5, #0x90c2, lsl 16
	movk	x5, #0xbff5, lsl 32
	movk	x5, #0xfc31, lsl 48
	eor	x5, x2, x5
	eor	x9, x9, x5
	movz	x4, #0x0
	movk	x4, #0xc6e0, lsl 16
	mov	x1, #0x80000
	movz	x2, #0x2325
	movk	x2, #0x8422, lsl 16
	movk	x2, #0x9ce4, lsl 32
	movk	x2, #0xcbf2, lsl 48
	movz	x3, #0x1b3
	movk	x3, #0x100, lsl 32
54:
	ldrb	w5, [x4], #1
	eor	x2, x2, x5
	mul	x2, x2, x3
	subs	x1, x1, #1
	b.ne	54b
	movz	x5, #0x2325
	movk	x5, #0x90c2, lsl 16
	movk	x5, #0xbff5, lsl 32
	movk	x5, #0xfc31, lsl 48
	eor	x5, x2, x5
	eor	x9, x9, x5
	movz	x4, #0x0
	movk	x4, #0xc6e8, lsl 16
	mov	x1, #0x80000
	movz	x2, #0x2325
	movk	x2, #0x8422, lsl 16
	movk	x2, #0x9ce4, lsl 32
	movk	x2, #0xcbf2, lsl 48
	movz	x3, #0x1b3
	movk	x3, #0x100, lsl 32
55:
	ldrb	w5, [x4], #1
	eor	x2, x2, x5
	mul	x2, x2, x3
	subs	x1, x1, #1
	b.ne	55b
	movz	x5, #0x5b
	movk	x5, #0x53b6, lsl 16
	movk	x5, #0xb049, lsl 32
	movk	x5, #0xa161, lsl 48
	eor	x5, x2, x5
	eor	x9, x9, x5
	movz	x4, #0x0
	movk	x4, #0xc6f0, lsl 16
	mov	x1, #0x80000
	movz	x2, #0x2325
	movk	x2, #0x8422, lsl 16
	movk	x2, #0x9ce4, lsl 32
	movk	x2, #0xcbf2, lsl 48
	movz	x3, #0x1b3
	movk	x3, #0x100, lsl 32
56:
	ldrb	w5, [x4], #1
	eor	x2, x2, x5
	mul	x2, x2, x3
	subs	x1, x1, #1
	b.ne	56b
	movz	x5, #0x2325
	movk	x5, #0x90c2, lsl 16
	movk	x5, #0xbff5, lsl 32
	movk	x5, #0xfc31, lsl 48
	eor	x5, x2, x5
	eor	x9, x9, x5
	movz	x4, #0x0
	movk	x4, #0xc6f8, lsl 16
	mov	x1, #0x80000
	movz	x2, #0x2325
	movk	x2, #0x8422, lsl 16
	movk	x2, #0x9ce4, lsl 32
	movk	x2, #0xcbf2, lsl 48
	movz	x3, #0x1b3
	movk	x3, #0x100, lsl 32
57:
	ldrb	w5, [x4], #1
	eor	x2, x2, x5
	mul	x2, x2, x3
	subs	x1, x1, #1
	b.ne	57b
	movz	x5, #0x2325
	movk	x5, #0x90c2, lsl 16
	movk	x5, #0xbff5, lsl 32
	movk	x5, #0xfc31, lsl 48
	eor	x5, x2, x5
	eor	x9, x9, x5
	movz	x4, #0x0
	movk	x4, #0xc700, lsl 16
	mov	x1, #0x80000
	movz	x2, #0x2325
	movk	x2, #0x8422, lsl 16
	movk	x2, #0x9ce4, lsl 32
	movk	x2, #0xcbf2, lsl 48
	movz	x3, #0x1b3
	movk	x3, #0x100, lsl 32
58:
	ldrb	w5, [x4], #1
	eor	x2, x2, x5
	mul	x2, x2, x3
	subs	x1, x1, #1
	b.ne	58b
	movz	x5, #0x2325
	movk	x5, #0x90c2, lsl 16
	movk	x5, #0xbff5, lsl 32
	movk	x5, #0xfc31, lsl 48
	eor	x5, x2, x5
	eor	x9, x9, x5
	movz	x4, #0x0
	movk	x4, #0xc708, lsl 16
	mov	x1, #0x80000
	movz	x2, #0x2325
	movk	x2, #0x8422, lsl 16
	movk	x2, #0x9ce4, lsl 32
	movk	x2, #0xcbf2, lsl 48
	movz	x3, #0x1b3
	movk	x3, #0x100, lsl 32
59:
	ldrb	w5, [x4], #1
	eor	x2, x2, x5
	mul	x2, x2, x3
	subs	x1, x1, #1
	b.ne	59b
	movz	x5, #0x4a8b
	movk	x5, #0xccb6, lsl 16
	movk	x5, #0xd1bb, lsl 32
	movk	x5, #0xea9f, lsl 48
	eor	x5, x2, x5
	eor	x9, x9, x5
	movz	x4, #0x0
	movk	x4, #0xc710, lsl 16
	mov	x1, #0x80000
	movz	x2, #0x2325
	movk	x2, #0x8422, lsl 16
	movk	x2, #0x9ce4, lsl 32
	movk	x2, #0xcbf2, lsl 48
	movz	x3, #0x1b3
	movk	x3, #0x100, lsl 32
60:
	ldrb	w5, [x4], #1
	eor	x2, x2, x5
	mul	x2, x2, x3
	subs	x1, x1, #1
	b.ne	60b
	movz	x5, #0x2325
	movk	x5, #0x90c2, lsl 16
	movk	x5, #0xbff5, lsl 32
	movk	x5, #0xfc31, lsl 48
	eor	x5, x2, x5
	eor	x9, x9, x5
	movz	x4, #0x0
	movk	x4, #0xc718, lsl 16
	mov	x1, #0x80000
	movz	x2, #0x2325
	movk	x2, #0x8422, lsl 16
	movk	x2, #0x9ce4, lsl 32
	movk	x2, #0xcbf2, lsl 48
	movz	x3, #0x1b3
	movk	x3, #0x100, lsl 32
61:
	ldrb	w5, [x4], #1
	eor	x2, x2, x5
	mul	x2, x2, x3
	subs	x1, x1, #1
	b.ne	61b
	movz	x5, #0xced6
	movk	x5, #0x39cc, lsl 16
	movk	x5, #0x68a2, lsl 32
	movk	x5, #0xc839, lsl 48
	eor	x5, x2, x5
	eor	x9, x9, x5
	movz	x4, #0x0
	movk	x4, #0xc720, lsl 16
	mov	x1, #0x80000
	movz	x2, #0x2325
	movk	x2, #0x8422, lsl 16
	movk	x2, #0x9ce4, lsl 32
	movk	x2, #0xcbf2, lsl 48
	movz	x3, #0x1b3
	movk	x3, #0x100, lsl 32
62:
	ldrb	w5, [x4], #1
	eor	x2, x2, x5
	mul	x2, x2, x3
	subs	x1, x1, #1
	b.ne	62b
	movz	x5, #0x9959
	movk	x5, #0x109f, lsl 16
	movk	x5, #0xa504, lsl 32
	movk	x5, #0xb648, lsl 48
	eor	x5, x2, x5
	eor	x9, x9, x5
	movz	x4, #0x0
	movk	x4, #0xc728, lsl 16
	mov	x1, #0x80000
	movz	x2, #0x2325
	movk	x2, #0x8422, lsl 16
	movk	x2, #0x9ce4, lsl 32
	movk	x2, #0xcbf2, lsl 48
	movz	x3, #0x1b3
	movk	x3, #0x100, lsl 32
63:
	ldrb	w5, [x4], #1
	eor	x2, x2, x5
	mul	x2, x2, x3
	subs	x1, x1, #1
	b.ne	63b
	movz	x5, #0x318a
	movk	x5, #0xd725, lsl 16
	movk	x5, #0xdf0f, lsl 32
	movk	x5, #0xf055, lsl 48
	eor	x5, x2, x5
	eor	x9, x9, x5
	movz	x4, #0x0
	movk	x4, #0xc730, lsl 16
	mov	x1, #0x80000
	movz	x2, #0x2325
	movk	x2, #0x8422, lsl 16
	movk	x2, #0x9ce4, lsl 32
	movk	x2, #0xcbf2, lsl 48
	movz	x3, #0x1b3
	movk	x3, #0x100, lsl 32
64:
	ldrb	w5, [x4], #1
	eor	x2, x2, x5
	mul	x2, x2, x3
	subs	x1, x1, #1
	b.ne	64b
	movz	x5, #0x378e
	movk	x5, #0xea09, lsl 16
	movk	x5, #0xabb9, lsl 32
	movk	x5, #0x2c81, lsl 48
	eor	x5, x2, x5
	eor	x9, x9, x5
	movz	x4, #0x0
	movk	x4, #0xc738, lsl 16
	mov	x1, #0x80000
	movz	x2, #0x2325
	movk	x2, #0x8422, lsl 16
	movk	x2, #0x9ce4, lsl 32
	movk	x2, #0xcbf2, lsl 48
	movz	x3, #0x1b3
	movk	x3, #0x100, lsl 32
65:
	ldrb	w5, [x4], #1
	eor	x2, x2, x5
	mul	x2, x2, x3
	subs	x1, x1, #1
	b.ne	65b
	movz	x5, #0x1755
	movk	x5, #0xf8f, lsl 16
	movk	x5, #0x8ccc, lsl 32
	movk	x5, #0x18dd, lsl 48
	eor	x5, x2, x5
	eor	x9, x9, x5
	movz	x4, #0x0
	movk	x4, #0xc740, lsl 16
	mov	x1, #0x80000
	movz	x2, #0x2325
	movk	x2, #0x8422, lsl 16
	movk	x2, #0x9ce4, lsl 32
	movk	x2, #0xcbf2, lsl 48
	movz	x3, #0x1b3
	movk	x3, #0x100, lsl 32
66:
	ldrb	w5, [x4], #1
	eor	x2, x2, x5
	mul	x2, x2, x3
	subs	x1, x1, #1
	b.ne	66b
	movz	x5, #0x44f1
	movk	x5, #0x418d, lsl 16
	movk	x5, #0xe1e6, lsl 32
	movk	x5, #0x1cd7, lsl 48
	eor	x5, x2, x5
	eor	x9, x9, x5
	movz	x4, #0x0
	movk	x4, #0xc748, lsl 16
	mov	x1, #0x80000
	movz	x2, #0x2325
	movk	x2, #0x8422, lsl 16
	movk	x2, #0x9ce4, lsl 32
	movk	x2, #0xcbf2, lsl 48
	movz	x3, #0x1b3
	movk	x3, #0x100, lsl 32
67:
	ldrb	w5, [x4], #1
	eor	x2, x2, x5
	mul	x2, x2, x3
	subs	x1, x1, #1
	b.ne	67b
	movz	x5, #0x2325
	movk	x5, #0x90c2, lsl 16
	movk	x5, #0xbff5, lsl 32
	movk	x5, #0xfc31, lsl 48
	eor	x5, x2, x5
	eor	x9, x9, x5
	movz	x4, #0x0
	movk	x4, #0xc750, lsl 16
	mov	x1, #0x80000
	movz	x2, #0x2325
	movk	x2, #0x8422, lsl 16
	movk	x2, #0x9ce4, lsl 32
	movk	x2, #0xcbf2, lsl 48
	movz	x3, #0x1b3
	movk	x3, #0x100, lsl 32
68:
	ldrb	w5, [x4], #1
	eor	x2, x2, x5
	mul	x2, x2, x3
	subs	x1, x1, #1
	b.ne	68b
	movz	x5, #0x2325
	movk	x5, #0x90c2, lsl 16
	movk	x5, #0xbff5, lsl 32
	movk	x5, #0xfc31, lsl 48
	eor	x5, x2, x5
	eor	x9, x9, x5
	movz	x4, #0x0
	movk	x4, #0xc758, lsl 16
	mov	x1, #0x80000
	movz	x2, #0x2325
	movk	x2, #0x8422, lsl 16
	movk	x2, #0x9ce4, lsl 32
	movk	x2, #0xcbf2, lsl 48
	movz	x3, #0x1b3
	movk	x3, #0x100, lsl 32
69:
	ldrb	w5, [x4], #1
	eor	x2, x2, x5
	mul	x2, x2, x3
	subs	x1, x1, #1
	b.ne	69b
	movz	x5, #0x2325
	movk	x5, #0x90c2, lsl 16
	movk	x5, #0xbff5, lsl 32
	movk	x5, #0xfc31, lsl 48
	eor	x5, x2, x5
	eor	x9, x9, x5
	movz	x4, #0x0
	movk	x4, #0xc760, lsl 16
	mov	x1, #0x80000
	movz	x2, #0x2325
	movk	x2, #0x8422, lsl 16
	movk	x2, #0x9ce4, lsl 32
	movk	x2, #0xcbf2, lsl 48
	movz	x3, #0x1b3
	movk	x3, #0x100, lsl 32
70:
	ldrb	w5, [x4], #1
	eor	x2, x2, x5
	mul	x2, x2, x3
	subs	x1, x1, #1
	b.ne	70b
	movz	x5, #0x5311
	movk	x5, #0x7a22, lsl 16
	movk	x5, #0x13e7, lsl 32
	movk	x5, #0xca, lsl 48
	eor	x5, x2, x5
	eor	x9, x9, x5
	movz	x4, #0x0
	movk	x4, #0xc768, lsl 16
	mov	x1, #0x80000
	movz	x2, #0x2325
	movk	x2, #0x8422, lsl 16
	movk	x2, #0x9ce4, lsl 32
	movk	x2, #0xcbf2, lsl 48
	movz	x3, #0x1b3
	movk	x3, #0x100, lsl 32
71:
	ldrb	w5, [x4], #1
	eor	x2, x2, x5
	mul	x2, x2, x3
	subs	x1, x1, #1
	b.ne	71b
	movz	x5, #0x42c5
	movk	x5, #0x6838, lsl 16
	movk	x5, #0x9fba, lsl 32
	movk	x5, #0x9635, lsl 48
	eor	x5, x2, x5
	eor	x9, x9, x5
	movz	x4, #0x0
	movk	x4, #0xc770, lsl 16
	mov	x1, #0x80000
	movz	x2, #0x2325
	movk	x2, #0x8422, lsl 16
	movk	x2, #0x9ce4, lsl 32
	movk	x2, #0xcbf2, lsl 48
	movz	x3, #0x1b3
	movk	x3, #0x100, lsl 32
72:
	ldrb	w5, [x4], #1
	eor	x2, x2, x5
	mul	x2, x2, x3
	subs	x1, x1, #1
	b.ne	72b
	movz	x5, #0x3cbc
	movk	x5, #0x722, lsl 16
	movk	x5, #0x97d6, lsl 32
	movk	x5, #0x7065, lsl 48
	eor	x5, x2, x5
	eor	x9, x9, x5
	movz	x4, #0x0
	movk	x4, #0xc778, lsl 16
	mov	x1, #0x80000
	movz	x2, #0x2325
	movk	x2, #0x8422, lsl 16
	movk	x2, #0x9ce4, lsl 32
	movk	x2, #0xcbf2, lsl 48
	movz	x3, #0x1b3
	movk	x3, #0x100, lsl 32
73:
	ldrb	w5, [x4], #1
	eor	x2, x2, x5
	mul	x2, x2, x3
	subs	x1, x1, #1
	b.ne	73b
	movz	x5, #0x59fe
	movk	x5, #0x9789, lsl 16
	movk	x5, #0x118, lsl 32
	movk	x5, #0x713c, lsl 48
	eor	x5, x2, x5
	eor	x9, x9, x5
	str	x9, [x20, #0x0]
	str	x9, [x20, #0x20]
	str	x9, [x20, #0x40]
	str	x9, [x20, #0x60]
	str	x9, [x20, #0x80]
	str	x9, [x20, #0xa0]
	str	x9, [x20, #0xc0]
	str	x9, [x20, #0xe0]
	movz	w8, #0x3c00
	movk	w8, #0x1186, lsl 16
	ldr	w9, [x8]
	orr	w9, w9, #2
	str	w9, [x8]
1:	b	1b

