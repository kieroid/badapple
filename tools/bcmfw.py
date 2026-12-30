#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0+ OR MIT
# Copyright (c) 2026 kiki <kieran@lavato.net>
"""Rename the wifi and Bluetooth firmware from an iOS root filesystem to the
names brcmfmac and hci_bcm4377 ask for.

usage: bcmfw.py <ios root> <output dir> [board]

The XS Max (d331p, the default) has a BCM4377 B2 on the genie island, the XR
(n841) a BCM4357 B1 on yodak, going by /arm-io/wlan module-instance and the
PCI revision. Each wifi file keeps its region, module, vendor and version
in its new name, so the driver picks the right one from the OTP and the
antenna SKU m1n1 passes on.

The XR's Bluetooth is on UART. Its patchram is not a file but sits inside
usr/sbin/BlueTool, one per module vendor. hci_bcm asks for one file per
board, so this takes the USI build: the module our XR has. A Murata XR gets
the USI config block too; shortcut: pick by the wifi OTP's vendor once a
Murata XR turns up.
"""

import pathlib
import re
import shutil
import sys

# board: wifi firmware dir, island, brcmfmac name, Bluetooth on PCIe or the
# name of the UART patchram in BlueTool
BOARDS = {
    "d331p": ("C-4377__s-B2", "geniek", "brcmfmac4377b3-pcie", True),
    "n841": ("C-4357__s-B1", "yodak", "brcmfmac4357-pcie", b"BCM4357B1 Olympic Yoda-K_US USI"),
}

if len(sys.argv) not in (3, 4) or len(sys.argv) == 4 and sys.argv[3] not in BOARDS:
    sys.exit(f"usage: bcmfw.py <ios root> <output dir> [{'|'.join(BOARDS)}]")
CHIPDIR, ISLAND, WIFI, HAS_BT = BOARDS[sys.argv[3] if len(sys.argv) == 4 else "d331p"]
WLAN = "System/Library/DriverExtensions/com.apple.DriverKit-AppleBCMWLAN.dext/Firmware/" + CHIPDIR
BT = "usr/share/firmware/bluetooth"

root = pathlib.Path(sys.argv[1])
out = pathlib.Path(sys.argv[2]) / "lib/firmware/brcm"
out.mkdir(parents=True, exist_ok=True)
wifi = WIFI + ".apple," + ISLAND
bt = "brcmbt4377b2-apple," + ISLAND
ext = {"trx": "bin", "clmb": "clm_blob", "txcb": "txcap_blob"}

for f in (root / WLAN).iterdir():
    # geniek-NA.clmb -> brcmfmac4377b3-pcie.apple,geniek-NA.clm_blob
    m = re.fullmatch(ISLAND + r"(-\w+)?\.(trx|clmb|txcb)", f.name)
    if m:
        shutil.copy(f, out / f"{wifi}{m[1] or ''}.{ext[m[2]]}")
        continue
    # P-geniek-NA_M-DTCK_V-m__m-5.3.txt -> ...apple,geniek-DTCK-m-5.3-NA.txt
    m = re.fullmatch(r"P-" + ISLAND + r"(-\w+)?_M-(\w+)_V-(\w)__m-([\d.]+)\.txt", f.name)
    if m:
        shutil.copy(f, out / f"{wifi}-{m[2]}-{m[3]}-{m[4]}{m[1] or ''}.txt")

for f in (root / BT).iterdir() if HAS_BT is True else ():
    # BCM4377B2_..._PCIE_Genie_OS_MUR_....bin -> brcmbt4377b2-apple,geniek-m.bin
    m = re.fullmatch(r"BCM4377B2_.*PCIE_Genie_OS_(MUR|USI)_\d+\.bin", f.name)
    if m:
        shutil.copy(f, out / f"{bt}-{m[1][0].lower()}.bin")
        continue
    # The patch tables come per region too. The driver asks for one per vendor.
    m = re.fullmatch(r"BCM4377B2_CRBv1_Genie_OS_(MUR|USI)_K_NA_\d+\.ptb", f.name)
    if m:
        shutil.copy(f, out / f"{bt}-{m[1][0].lower()}.ptb")


def hcd(tool, name):
    """The patchram holding name: the first run of Write RAM (4c fc) records
    that chains over name and ends in Launch RAM (4e fc)."""
    at = tool.find(name)
    if at < 0:
        sys.exit("bcmfw.py: no " + name.decode() + " in BlueTool")
    for start in range(max(0, at - 300000), at):
        p = start
        while p + 2 < len(tool) and tool[p] == 0x4C and tool[p + 1] == 0xFC:
            p += 3 + tool[p + 2]
        if p > at and tool[p:p + 2] == b"\x4e\xfc":
            return tool[start:p + 3 + tool[p + 2]]
    sys.exit("bcmfw.py: no patchram around " + name.decode())

if isinstance(HAS_BT, bytes):
    tool = (root / "usr/sbin/BlueTool").read_bytes()
    # hci_bcm wants brcm/BCM.<board compatible>.hcd for a chip btbcm can't name.
    (out / f"BCM.apple,{sys.argv[3]}.hcd").write_bytes(hcd(tool, HAS_BT))
