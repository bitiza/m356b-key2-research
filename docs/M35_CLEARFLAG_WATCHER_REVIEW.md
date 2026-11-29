# M35 (s5e8835) — `clearflag` watcher review

Firmware `M356BXXU8DZE3`, LK image. `runtime = 0xf470f000 + file_offset`.
This documents exactly what `watch_and_run.py clearflag` does, so that device
recovery is an explicit operator action and is never triggered automatically.

## 1. The watcher (`tools/watch_and_run.py`)

A passive USB watcher, not a driver:

1. Opens `usb.core.find(idVendor=0x04E8, idProduct=0x685D)` and records the
   current device address (if any).
2. Polls once per second until either a **fresh enumeration** appears (the
   device disappeared and came back, or the address changed) or a 2400 s
   deadline passes.
3. On a fresh enumeration it sleeps 1.5 s, then runs the configured action with
   `m35_exec.py` (here: `clearflag`) and exits with that command's status.

It performs **no** USB traffic of its own beyond enumeration polling, and it
will not fire while the phone sits at a spent session — it requires the operator
to power-cycle and re-enter Download Mode.

## 2. The action (`m35_exec.py clearflag`)

`clearflag()` is a one-liner:

```python
def clearflag(self):
    return self.setparam(4, 0)
```

i.e. `param_set(item = 4, value = 0, save = 1)`.

### 2.1 `setparam` mechanism

The LK function `param_set` is reached through the proven CONTEXT_RESTORE chain
(the same shape as the loader/block-I/O payloads):

```
CONTEXT_RESTORE 0xf49370e0   (forces x0 = -1)
  -> gadget 0xf482711c       (mov x0, x8 ; ... ; br x2)
  -> param_set  0xf485e5e0   (x0 = item=4, x1 = value=0, x2 = save=1)
  -> RESET_STUB 0xf48023fc   (reset via write 2 to 0x11863c00)
```

The frame is staged at `0xe0000000` (context) and `0xe0100000` (stack), the
reply pointer is redirected to the context, and hook1 is armed with
CONTEXT_RESTORE. After the chain runs, the device resets. The success/failure
signal is the same as every other payload in this port: if the device still
answers `cmd(100,0)` after the trigger, the chain did not take.

### 2.2 What `param_set(4, 0, save=1)` does

* `item = 4` is the **download-mode flag** in the param partition (see
  `dumpparam`/`close_session` docstrings: a successful Odin session clears item 4
  and sets item 5 = 3 before saving).
* `value = 0` clears it.
* `save = 1` persists the param block to flash so the clear survives reboot.

The param window is at `0xf4c75690`; item 4 lives at `0xf4c758c4` (offset
`+0x234`), the init flag at `0xf4c75698`, and the save offset at `0xf4c756a0`.

## 3. Safety properties

* It does **not** factory-reset the device.
* It does **not** flash any partition and does **not** touch the fuse/OTP.
* It is the **same recovery path a normal Odin session takes** (clear the
  download flag and save), invoked directly instead of via `op 103 sub 0`.
* The only on-device effect is writing `param item 4 = 0` (persisted).

## 4. Do-not-auto-trigger policy

* `watch_and_run.py` only runs when invoked explicitly and only fires on a
  **fresh** Download-Mode enumeration. It is not a daemon and installs no
  timers.
* Device recovery must remain an operator decision: the correct sequence is
  (1) operator power-cycles and re-enters Download Mode, (2) `watch_and_run.py
  clearflag --yes` is run explicitly.
* The read-only sibling `dumpparam` dumps the 0x2000-byte param window and
  writes a patched copy with item 4 = 0 to the host (`param_win_fixed.bin`);
  it performs **no** device write.

## 5. Established vs unknown

* Established: the exact chain, the `param_set` call site, item 4's meaning,
  and the reset path.
* Unknown: the full param-partition item table beyond items 4/5 (only the
  window the port uses has been decoded); the reason a particular session
  leaves the flag stuck is inferred, not measured.
