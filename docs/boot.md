# Boot

`make boot` does it all. The phone goes from DFU (`05ac:1227`) to recovery
(`05ac:1281`), then speaks Apple's usual recovery protocol. iBSS and iBEC are
the same binary. We keep iBSS because it brings up DRAM and the display.

```text
SecureROM, pwned by usbliter8
  -> patched iBSS
  -> device tree, empty trustcache, coprocessor firmware
  -> m1n1, in place of a restore kernelcache
  -> Linux, 16K pages
```

Booting from the NVMe uses a small m1n1 that loads the newest `.bin` there.

## Image4 patch

`tools/iboot-image4-patch.py` finds `image4_validate_property_callback`
(0x2bf20) by the `EKEY` literal, walks back to `pacibsp` and writes
`mov w0, #0; ret`. Searching forward for `ret` doesn't work, since iBoot
returns with `retab`.

A manifest is still needed. Since the A11 they're tied to the ECID, so
there's no `0x8020` IM4M. `0x8015.im4m` works as filler.

| patch | manifest | result |
|---|---|---|
| verdict branch at 0x5c530 | none | nothing extracted, crash |
| callback at 0x2bf20 | borrowed | "image not valid" |
| callback at 0x2bf20 | borrowed, plus the fix | boots |

## Payload

| stage | upload as |
|---|---|
| device tree | `rdtr`, then `devicetree` |
| empty trustcache (24 bytes: version 1, a uuid, no entries) | `rtsc`, then `firmware` |
| coprocessor firmware, optional | img4 with the ticket, then `firmware` |
| `m1n1-idevice.macho` plus payload, lzss | `rkrn`, then `bootx` |

`bootx` wants a Mach-O and silently ignores a raw image. Uploading while in
DFU breaks the exploit's handler, so `tools/iboot-boot.sh` checks the mode
before each send. It also sends `gfx.img4` and `sio.img4` if the phone's
`build/iboot` folder has them.

## Coprocessor firmware

iBoot only loads `gfxf`, `siof`, `aopf` and the rest if the ticket lists
them. Borrowed IM4Ms don't, so `make ticket` gets one for your phone from
Apple's TSS. iBoot then adds `segment-ranges` to the ADT node, and m1n1
enables the DT node (`m1n1-0015`).

## Pwned DFU

All on `bmRequestType` 0x21:

| request | does |
|---|---|
| 1 | download, 0x800 bytes at a time, zero length ends it |
| 6 | abort |
| 8 | jump to the image. The device stops answering |

```console
$ cat /sys/bus/usb/devices/*/serial
CPID:8020 ... BDID:1A ... PWND:[usbliter8]
```

## From the NVMe

`make bootbin` builds `boot.bin` (m1n1, bootargs, DT, kernel, initramfs) for
the FAT partition, and `kernelcache-chainload.img4`, which is m1n1 with
`chainload=<PARTUUID>;*`. It boots the newest `.bin` by FAT time, the later
name on a tie. Hold volume down for a menu. The phone's clock isn't set, so
`touch -d` new files. A germin8 board can send this chain without a PC.

## m1n1 patches

| patch | what |
|---|---|
| 0001 | T8020 USB: complex registers, power domains, USB DART stream 0 |
| 0002 | halt instead of reboot on a fault, clear the SError at the top of RAM |
| 0003 | keep the log on screen with a payload |
| 0004 | proxyclient: an unparsable ADT property is not fatal |
| 0005 | A12 MIDR parts |
| 0007 | dwc2: cache maintenance on DMA buffers, PHY width |
| 0008 | CPU start block at pmgr + 0xd4000 |
| 0009 | A12 chicken bits |
| 0010 | dwc2 errors on the framebuffer |
| 0012 | CPU and GPU rails to software |
| 0013 | PCIe on T8020 |
| 0015 | enable coprocessor nodes iBoot loaded firmware for |
| 0016 | `wcslen`, needed by Rust's core from 1.99 |
| 0017 | T8020 NVMe, SART v1, ascwrap-v2 ASCs, chainload, boot menu |
| 0018 | leave SIO off when iBoot didn't load its firmware |
| 0019 | let clang assemble the hypervisor's `casal` |
| 0020 | the XR's wlan node, which sits under its UART |

Every boot hits an SError at `L2C_ERR_ADR` 0x8ec78c000. We don't know why.
Its status register is write-1-to-clear.
