#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0+ OR MIT
# Copyright (c) 2026 kiki <kieran@lavato.net>
"""Upload an image to a pwned DFU device and run it.

usbliter8 exploits the phone's bootrom over USB and leaves it in DFU with a
patched request handler. That handler keeps the standard DFU download request
and adds two of its own, so sending an image is DFU_DNLOAD in chunks, a zero
length DNLOAD to end the transfer, and then request 8 to jump to what was just
uploaded. Request 7 demotes the chip, which we do not need.

A pwned device is the usual Apple DFU product id with PWND in its serial, for
instance:

    CPID:8020 CPRV:11 CPFM:03 SCEP:01 BDID:1A ECID:... PWND:[usbliter8]

The image is the patched iBSS. The bootrom jumps to it without checking a
signature, which is what puts the phone in recovery mode with DRAM up.

Usage:
    dfuboot.py <image>      upload and jump to it
"""

import sys
from pathlib import Path

import usb.core
import usb.util

DFU_PRODUCT = 0x1227

# 1 and 6 are DFU_DNLOAD and DFU_ABORT from the DFU spec. 8 is the exploit
# handler's own "jump to the uploaded image".
REQ_DNLOAD = 1
REQ_CLRSTATUS = 4
REQ_ABORT = 6
REQ_BOOT = 8
OUT_REQUEST = 0x21

# What the handler accepts in one control transfer. At full speed, as
# through germin8's passthrough, more than three packets never finish.
CHUNK = 0x800
CHUNK_FULL_SPEED = 192


def find_pwned():
    for device in usb.core.find(find_all=True, idProduct=DFU_PRODUCT):
        try:
            serial = device.serial_number
        except (usb.core.USBError, NotImplementedError):
            continue
        if serial and "PWND:[" in serial:
            return device, serial

    raise SystemExit(
        "no pwned DFU device (05ac:1227 with PWND in its serial). Put the "
        "phone in DFU, run usbliter8, then move the cable to this machine.")


def main():
    if len(sys.argv) != 2:
        raise SystemExit(f"usage: {sys.argv[0]} <image>")

    image = Path(sys.argv[1])
    data = image.read_bytes()

    device, serial = find_pwned()
    print(f"  {serial}")

    chunk = CHUNK_FULL_SPEED if device.speed == usb.util.SPEED_FULL else CHUNK
    print(f"upload {image} ({len(data)} bytes)")
    for offset in range(0, len(data), chunk):
        device.ctrl_transfer(OUT_REQUEST, REQ_DNLOAD, 0, 0,
                             data[offset:offset + chunk], 5000)
    device.ctrl_transfer(OUT_REQUEST, REQ_DNLOAD, 0, 0, None, 1000)

    # Request 8 points DFU's return at the image and CLRSTATUS leaves DFU, as
    # germin8 does it. The image takes over before the status stages come
    # back, so errors here are the jump happening, not a failure.
    print("boot")
    for request in (REQ_BOOT, REQ_CLRSTATUS, REQ_ABORT):
        try:
            device.ctrl_transfer(OUT_REQUEST, request, 0, 0, None, 1000)
        except usb.core.USBError as error:
            print(f"  request {request}: {error}")


if __name__ == "__main__":
    main()
