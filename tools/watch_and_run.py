#!/usr/bin/env python3
"""Wait for the phone to re-enumerate in download mode, then run one action.

Usage: watch_and_run.py <action> [args...]
Tracks the USB address so it fires on a *fresh* enumeration (after a power
cycle / download-mode re-entry), not the stale one.
"""
import subprocess
import sys
import time

import usb.core

VID, PID = 0x04E8, 0x685D
DEADLINE_S = 2400
HERE = "/home/kali/Desktop/samsung_m35/work"

action = sys.argv[1:]
if not action:
    sys.exit("usage: watch_and_run.py <action> [args...]")

def find():
    try:
        return usb.core.find(idVendor=VID, idProduct=PID)
    except usb.core.USBError:
        return None

d = find()
last = d.address if d is not None else None
print(f"watching 04e8:685d (current addr={last}) ...", flush=True)

end = time.time() + DEADLINE_S
gone = False
while time.time() < end:
    d = find()
    if d is None:
        if not gone:
            print("device gone", flush=True)
        gone = True
    else:
        addr = d.address
        if gone or (last is not None and addr != last) or last is None:
            print(f"fresh enumeration addr={addr} -> {action}", flush=True)
            time.sleep(1.5)
            rc = subprocess.call([sys.executable, "m35_exec.py", *action], cwd=HERE)
            sys.exit(rc)
        last = addr
    time.sleep(1)
sys.exit("timed out waiting for a fresh download-mode enumeration")
