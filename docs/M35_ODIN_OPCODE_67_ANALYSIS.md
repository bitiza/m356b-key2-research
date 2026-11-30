# Samsung M35 Odin Opcode 0x67 (cmd 103) & Reset Handler Analysis

**Target**: Samsung Galaxy M35 5G (`SM-M356B`), Exynos 1380 (`s5e8835`), firmware
`M356BXXU8DZE3` (`sboot.bin` LK file base `0xf4800000`, runtime base
`0xf470f000`).

All addresses below are **runtime** addresses: `runtime = 0xf470f000 + file_offset`.
Every claim in this document was re-checked against `sboot.bin` with Capstone
before publication. Anything not directly visible in the image is labelled as
inference.

---

## 1. Executive Summary

1. **Subcommand `0x00` (`DOWNLOAD_COMPLETE`)** finishes the session: it clears
   PARAM item 4, sets item 5 to 3, saves PARAM, replies `0x67`, and then
   **wipes `0xce800000` (126 MiB) and `0xc5000000` (76 MiB)**.
   It only reaches the wipe when bits 4-11 of PARAM item 4 are 0
   (`ubfx w2,w0,#4,#8`); the `0x641` download-failure value yields `0x64`
   there and the path returns a NAK instead.
2. **Subcommand `0x01` (`ODIN_RESET`)** sends an `0x67` reply and calls
   `_sys_restart('N', "ODIN_RESET", "null")`. It **does not memset the staging
   buffer**. Because `_sys_restart` only writes the Download-Mode magic
   (`0x12345601`) to PMU `INFORM3` (`0x1186080c`) when the reason string equals
   `"download"`, this path is a normal warm reboot, not a Download-Mode reboot.
3. **Subcommand `0x02`** is not implemented. It takes the default branch
   (`0xf48bbbf4`) and returns the all-`0xff` NAK packet; the device state is
   otherwise unchanged. No reboot occurs.
4. **Subcommand `0x04`** logs `"change protocol.."` and returns an `0x67` reply.
5. No stock Odin USB command reaches the `"download"` reason. A payload running
   in EL1 can instead write `0x12345601` to `0x1186080c` and trigger a reset via
   bit 1 of `0x11863c00`.

### What the earlier review got wrong

| Claim | Reality |
| :--- | :--- |
| Jump table `0xf498fdc0` holds 64-bit handler pointers | It holds **16-bit offsets**; `target = 0xf48bb648 + raw*4` |
| `process_rqt_close` prologue is `stp/mov/ldrb w19,[x0,#1]` | It is `ldr w8,[sp,#4]` (dispatcher already built the frame) |
| Subcmd `0x01` does `memset(0xc5000000,0,0x4c00000)` | **No memset at all** in subcmd `0x01` |
| Memsets use `0xf485b81c` | That is `memcpy`; the memset is `0xf485bb0c` |
| Subcmd `0x00` wipes `0xc5000000` first, then `0xce800000` | It wipes `0xce800000` (126 MiB) **first**, then `0xc5000000` (76 MiB) |
| `_sys_restart` writes INFORM3 at `0xf487b838` | The write is at `0xf487bae8..f0`, reached from the `"download"` compare at `0xf487b96c` |
| Default branch is `mov w0,#-1; str; b` | It rebuilds the reply pointer and emits an all-`0xff` packet |

---

## 2. Dispatch Architecture

The dispatcher reads the opcode from the request frame, subtracts 100, and
uses a **16-bit offset table**:

```assembly
0xf48bb620:  ldr    w2, [sp]              ; request opcode
0xf48bb624:  sub    w8, w2, #0x64         ; index = opcode - 100
0xf48bb628:  cmp    w8, #6
0xf48bb62c:  b.hi   0xf48bb658            ; unsupported -> log, then hang
0xf48bb630:  adrp   x9, 0xf498f000
0xf48bb634:  add    x9, x9, #0xdc0        ; x9 = 0xf498fdc0 (u16 table)
0xf48bb638:  adr    x10, 0xf48bb648       ; table base
0xf48bb63c:  ldrh   w11, [x9, x8, lsl #1]
0xf48bb640:  add    x10, x10, w11, lsl #2 ; target = base + raw*4
0xf48bb644:  br     x10
```

`0xf48bb658` logs and then loops on itself (`b 0xf48bb66c`), so an invalid
opcode wedges the loader rather than returning an error.

### 16-bit offset table at `0xf498fdc0`

| Index (opcode−100) | Opcode | Raw u16 | Target | Handler |
|:---:|:---:|:---:|:---:|:---|
| 0 | `100` (`0x64`) | `0x0000` | `0xf48bb648` | `bl 0xf48bc2c4` — `process_rqt_session` |
| 1 | `101` (`0x65`) | `0x000a` | `0xf48bb670` | `bl 0xf48bd070` — `process_rqt_pit` |
| 2 | `102` (`0x66`) | `0x000e` | `0xf48bb680` | `bl 0xf48bc898` — `process_rqt_data` |
| 3 | `103` (`0x67`) | `0x0012` | `0xf48bb690` | `process_rqt_close` (inline, §3) |
| 4 | `104` (`0x68`) | `0x01e0` | `0xf48bbdc8` | shared epilogue / immediate return |
| 5 | `105` (`0x69`) | `0x0031` | `0xf48bb70c` | `process_rqt_devinfo` |
| 6 | `106` (`0x6a`) | `0x0078` | `0xf48bb828` | extended query handler |

The thunks for 100–102 load `x0 = sp` and branch to the real handler on a
negative return (`tbz w0,#0x1f`), so the handler VAs shown are the functions,
not the table slots.

---

## 3. `process_rqt_close` (`0xf48bb690`)

The dispatcher already established the frame, so the handler reads the
subcommand byte from `[sp, #4]`. It does **not** re-read `[x0,#1]`.

```assembly
0xf48bb690:  ldr    w8, [sp, #4]       ; subcommand
0xf48bb694:  cmp    w8, #4
0xf48bb698:  b.eq   0xf48bbad0         ; subcmd 4 -> protocol change
0xf48bb69c:  cmp    w8, #1
0xf48bb6a0:  b.eq   0xf48bbb5c         ; subcmd 1 -> ODIN_RESET
0xf48bb6a4:  cbnz   w8, 0xf48bbbf4      ; any other non-zero -> NAK
0xf48bb6a8:  bl     0xf4864704         ; subcmd 0 -> download-complete check
```

### 3.1 Subcommand `0x00` — download complete and buffer wipe

Flow (all verified):

1. `0xf48bb6a8 bl 0xf4864704`; `cbz w0, 0xf48bbde0`. A zero return continues
   to the second check; non-zero takes `0xf48bb6b0` -> `0xf48bc1c8`, which
   fills the reply with `0xff` and sends the NAK.
2. `0xf48bbde0 bl 0xf4864384`; if `w0 == 0` jump to `0xf48bc158`.
3. `0xf48bc158..0xf48bc164`: `param_get`-style call
   (`w0 = 4`, `bl 0xf485ed6c`), then `ubfx w2, w0, #4, #8` and
   `cbz w2, 0xf48bc234`. If bits 4-11 of PARAM item 4 are non-zero (the
   `0x641` download-failure value gives `0x64`) the loader builds an all-`0xff`
   reply at `0xf48bc1c8..0xf48bc1f0`, so **the wipe is not reached**.
4. Bits 4-11 zero path (`0xf48bc234`):

```assembly
0xf48bc234:  mov    w0, #4
0xf48bc238:  mov    w3, #1
0xf48bc23c:  mov    w1, wzr
0xf48bc240:  mov    x2, xzr
0xf48bc244:  bl     0xf485e5e0        ; param_set(4, 0, save=1)
0xf48bc248:  mov    w0, #5
0xf48bc24c:  mov    w1, #3
0xf48bc250:  mov    w3, #1
0xf48bc254:  mov    x2, xzr
0xf48bc258:  bl     0xf485e5e0        ; param_set(5, 3, save=1)
...
0xf48bc280:  bl     0xf485e70c        ; save PARAM file
0xf48bc284:  mov    w0, #0x67
0xf48bc288:  mov    w1, wzr
0xf48bc28c:  bl     0xf48bb0f8        ; reply 0x67
```

Then the destructive part, **126 MiB first, then 76 MiB**:

```assembly
0xf48bc290:  mov    w0, #-0x31800000  ; 0xce800000
0xf48bc294:  mov    w2, #0x7e00000    ; 126 MiB
0xf48bc298:  mov    w1, wzr
0xf48bc29c:  bl     0xf485bb0c        ; memset(0xce800000, 0, 0x7e00000)
0xf48bc2a0:  mov    w0, #-0x3b000000  ; 0xc5000000
0xf48bc2a4:  mov    w2, #0x4c00000    ; 76 MiB
0xf48bc2a8:  mov    w1, wzr
0xf48bc2ac:  bl     0xf485bb0c        ; memset(0xc5000000, 0, 0x4c00000)
0xf48bc2b0:  b      0xf48bbdc8        ; epilogue
```

So `0x67 sub 0` is destructive **only on the successful-completion path**
(PARAM item 4 was already 0). On a device where item 4 is still set it returns
a NAK and does not wipe.

### 3.2 Subcommand `0x01` — `ODIN_RESET` (no memset)

```assembly
0xf48bbb5c:  adrp   x8, 0xf4ef2000
0xf48bbb60:  add    x8, x8, #0xa4e      ; reply-buffer global
...
0xf48bbbac:  mov    w8, #0x67
0xf48bbbb0:  strb   wzr, [x9, #4]!      ; clear packet
...
0xf48bbbc8:  strb   w8, [x0]            ; packet[0] = 0x67
0xf48bbbd4:  bl     0xf480f8bc          ; send 8-byte reply
0xf48bbbd8:  adrp   x1, 0xf4944000
0xf48bbbdc:  adrp   x2, 0xf4946000
0xf48bbbe0:  add    x1, x1, #0xb64      ; 0xf4944b64: "ODIN_RESET"
0xf48bbbe4:  add    x2, x2, #0x54       ; 0xf4946054: "null"
0xf48bbbe8:  mov    w0, #0x4e           ; 'N'
0xf48bbbec:  bl     0xf487b7dc          ; _sys_restart('N', "ODIN_RESET", "null")
0xf48bbbf0:  b      0xf48bbdc8
```

There is **no call to `memset`** anywhere on this path. The earlier claim that
`0x01` wipes `0xc5000000` was a misreading of subcommand `0x00`'s wipe block.

### 3.3 Subcommand `0x04` — protocol change

`0xf48bbad0` is the same reply-buffer setup as `0x01`, but it sends the `0x67`
packet and logs `"change protocol.."` (string at `0xf497ac1f`, loaded at
`0xf48bbb4c..0xf48bbb54`) before returning through the shared epilogue. It
performs no reset and no wipe.

### 3.4 Any other subcommand — NAK

`0xf48bbbf4` rebuilds the reply pointer and, when it is non-zero, jumps to
`0xf48bbec4`:

```assembly
0xf48bbec4:  mov    w8, #0xff
0xf48bbec8:  mov    x9, x0
0xf48bbecc:  strb   wzr, [x0, #5]
0xf48bbed0:  strb   w8, [x0, #3]
0xf48bbed4:  strb   w8, [x0, #2]
0xf48bbed8:  strb   w8, [x0, #1]
0xf48bbedc:  strb   w8, [x0]
0xf48bbee0:  strb   wzr, [x9, #4]!
0xf48bbee4:  strb   wzr, [x9, #3]
0xf48bbee8:  strb   wzr, [x9, #2]
0xf48bbeec:  mov    w1, #8
0xf48bbef0:  bl     0xf480f8bc        ; send [ff ff ff ff 00 00 00 00]
```

The packet is literally `ff ff ff ff 00 00 00 00`; the "return -1" is the
payload, not a register write. No restart, no wipe. If the reply pointer is
NULL the handler logs `"prb is null!\n"` (`0xf4983be1`) and hangs.

---

## 4. `_sys_restart` (`0xf487b7dc`)

Verified prologue and INFORM3 setup:

```assembly
0xf487b7dc:  pacibsp
0xf487b7e0:  sub    sp, sp, #0x1a0
...
0xf487b7f8:  mov    x19, x1              ; reason string
0xf487b7fc:  mov    w20, w0              ; reboot type
...
0xf487b8d4:  mov    w22, #0x80c
0xf487b8e0:  movk   w22, #0x1186, lsl #16 ; x22 = 0x1186080c (INFORM3)
```

The reason is compared against a sequence of strings. The relevant ones:

```assembly
0xf487b954:  ... log "restart for usb reset"
0xf487b96c:  add    x1, x1, #0xa37       ; 0xf4955a37: "download"
0xf487b974:  bl     0xf485bc5c           ; length-limited compare(reason, "download")
0xf487b978:  cbz    w0, 0xf487bae8       ; match -> arm INFORM3
...
0xf487ba54:  add    x1, x1, #0xb64       ; 0xf4944b64: "ODIN_RESET"
0xf487ba60:  bl     0xf485bc5c
0xf487ba64:  cbz    w0, 0xf487bac8       ; match -> log only
```

`"download"` path (`0xf487bae8`):

```assembly
0xf487bae8:  mov    w8, #0x5601
0xf487baec:  movk   w8, #0x1234, lsl #16 ; 0x12345601
0xf487baf0:  str    w8, [x22]             ; INFORM3 = 0x12345601
0xf487baf4:  b      0xf487bb78
```

`"ODIN_RESET"` path (`0xf487bac8`):

```assembly
0xf487bac8:  adrp   x0, 0xf494b000
0xf487bad0:  add    x0, x0, #0x260        ; "%s download done (%s)\n"
0xf487bad8:  mov    x2, x19
0xf487badc:  bl     0xf485ac2c            ; log
0xf487bae0:  bl     0xf48af6bc
0xf487bae4:  b      0xf487bb78
```

Both paths converge on `0xf487bb78`, which optionally patches `[x22]`, does the
final cleanup calls, and returns to the caller. **The `"ODIN_RESET"` branch
never writes `0x1186080c`.**

### Consequence for opcode `0x67 sub 1`

The call passes `"ODIN_RESET"`, so the compare at `0xf487b974` fails for the
`"download"` string and the INFORM3 magic is not written. The device performs
a normal `'N'` warm reboot.

### Hardware observation vs. this branch

Our own payload resets the device by writing bit 1 of `0x11863c00` and it
**does** come back to Download Mode, even though no code writes INFORM3 in that
path. The most likely explanation is the sticky PARAM item 4 download flag
(the same item that `0x67 sub 0` clears). This is an observation, not a
disassembly result: the two mechanisms are not proven to be identical.
Practical rule: set INFORM3 explicitly before any reset you depend on, and
never clear PARAM item 4 before a fuse.

---

## 5. PMU Registers

| Address | Name | Meaning |
| :--- | :--- | :--- |
| `0x1186080c` | `PMU_INFORM3` | `0x12345601` = arm Download Mode on the next boot |
| `0x11860808` | `PMU_INFORM2` | `0x12345602` = arm Recovery Mode (inference from INFORM3 semantics) |
| `0x11863c00` | `PMU_SYSTEM_RESET` | bit 1 triggers an immediate warm reset; our payloads use this |

The `INFORM3` value is built as `mov w8,#0x5601; movk w8,#0x1234,lsl#16`.
`0x1186080c` is never materialised as a literal in the image; it is formed as
`0x11860000 + 0x80c` in `x22`.

---

## 6. Practical Implications

1. **Do not send `0x67 sub 0` after staging.** On the success path it wipes
   `0xce800000..0xd6600000` (126 MiB) and `0xc5000000..0xc9c00000` (76 MiB),
   which includes the staging/decompression windows.
2. **`0x67 sub 1` does not wipe**, but it also does not re-enter Download Mode.
   It is a normal warm reboot.
3. **`0x67 sub 2` is a NAK**, not a Download-Mode return. It changes nothing.
4. **Headless re-entry** must be payload-driven: write `0x12345601` to
   `0x1186080c`, then set bit 1 of `0x11863c00`:

```assembly
/* EL1, MMU may be off; all registers are physical addresses */
movz    w8, #0x5601
movk    w8, #0x1234, lsl #16      /* 0x12345601 */
movz    w9, #0x080c
movk    w9, #0x1186, lsl #16      /* 0x1186080c */
str     w8, [x9]

movz    w9, #0x3c00
movk    w9, #0x1186, lsl #16      /* 0x11863c00 */
ldr     w8, [x9]
orr     w8, w8, #2
str     w8, [x9]
1:      b 1b
```

5. **Operational note**: a USB port reset does not re-arm the single LOKE
   session on this device. Re-enter Download Mode with the physical key
   combination (Power + Vol Down, USB connected) between runs.
