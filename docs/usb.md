# USB and console

## Console

- Output goes to the framebuffer until the display driver takes it over.
- `fb0` is the whole panel, 1242x2688, notch included.
- Input comes over the USB gadget: telnet on `172.16.42.1`, DHCP gives the
  host `172.16.42.2`, and a getty waits on `/dev/ttyGS0`.
- UART0 works for `earlycon` with a cable on the Lightning pins.

## The DART

`usb-device` is behind `dart-usb`, stream 0. iBSS leaves it in bypass, which
can't reach DRAM at 0x800000000, so the first DMA faults (`AHBErr`). m1n1
maps stream 0 and Linux uses `iommus = <&dart_usb 0>`.

## Remap widget

Entries at 0x28, 0x38 and 0x48, but only 0x48 matters. Its low byte becomes
address bits 35:32, and bits 24 and 25 enable DMA. Keep it at 0.

## PHY

Signal bits are 8 higher than on the M1. Cable connected is `BIT(16)`, host
role `7 << 20`. A working PHY reads `0x01c10003`.

## Non-posted writes

`bus@239000000` needs its own `nonposted-mmio`, or dwc2 drops every write. A
plain `ioremap` once raised an SError that killed the E cores. Use
`ioremap_np` everywhere on this SoC.

## First attach

The host often resets twice and never assigns an address (`error -71`).
Replugging fixes it, and so does the UDC's `soft_connect`, which also power
cycles the PHY (`DCTL_SFTDISCON` alone doesn't).

Until configured, the gadget restarts the controller every 3 s, then every
15 s after 10 tries, forever, so a cable moved late still works. An idle bus
reset restarts the quick tries. Don't poll the gadget: a busy m1n1 looks like
broken USB.
