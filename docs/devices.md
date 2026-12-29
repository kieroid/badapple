# Devices

The SoC code is shared by every A12 (T8020) phone. Each board just needs its
own device tree in `dts/`, and you pick it with `BOARD=`.

| Phone | Identifier | Board | `BOARD=` | Device tree |
|---|---|---|---|---|
| iPhone XS Max | iPhone11,6 | D331pAP | `d331p` (default) | `t8020-d331p.dts`, full |
| iPhone XR | iPhone11,8 | N841AP | `n841` | `t8020-n841.dts`, partial |

Grab the IPSW that matches your identifier. The other A12 devices (XS,
iPad mini 5, iPad Air 3) don't have a device tree yet.

## Features

- :white_check_mark: works
- :x: does not work yet
- :heavy_minus_sign: not in that board's device tree yet
- untested: the shared device tree should cover it, but nobody has tried
- anything else: how far it got

| Feature | XS Max | XR |
|---|---|---|
| Boot, console, USB gadget | :white_check_mark: | :white_check_mark: |
| NVMe boot with a menu, Nura | :white_check_mark: | untested |
| Display, brightness, screen off | :white_check_mark: | :white_check_mark: |
| Touch | :white_check_mark: | :white_check_mark: |
| SMP, cpufreq, cpuidle, thermal | :white_check_mark: | :white_check_mark: |
| Battery, buttons, poweroff, s2idle | :white_check_mark: | :white_check_mark: |
| Wifi | :white_check_mark: | :white_check_mark: |
| Bluetooth | :white_check_mark: | scans, pairing untested |
| GPU: GLES 3.0, Vulkan, OpenCL | :white_check_mark: | OpenCL passes `cl-test`, GLES and Vulkan untested |
| Audio: speakers, earpiece | :white_check_mark: | :white_check_mark: |
| Microphone | :white_check_mark: | :white_check_mark: |
| Barometer, compass, light, proximity, IMU | :white_check_mark: | :white_check_mark: |
| Modem boots, no calls or data | 5 minutes, no calibration | :white_check_mark: |
| Haptics, camera, cellular, HDR | :x: | :x: |

## Board differences

How the XR differs from the XS Max:

- Display: an LCD, so no panel driver. The pipe works as on the XS Max, but
  iBoot leaves `disp0_hilo` off. Brightness and screen off use the DWI
  backlight (docs/display.md).
- Wifi: a BCM4357 on the yodak island. `BOARD=n841` picks its firmware.
- Touch: powered by the Chestnut display PMU (only register 0x05 bit 4) and
  the SMC switches `rBK3` and `gP00`. Older bootloader (docs/touch.md).
- Bluetooth: on UART1 instead of PCIe, at 1.5 Mbaud (iOS uses 3). We load the
  USI patchram, the module in our XR. A Murata XR loads the same file, whose
  config block may not suit its radio. Untested.
- GPU: same G11P and firmware. Needs a ticket for this phone, like audio.
- Audio: wired as on the XS Max. Needs a ticket for this phone
  (docs/audio.md).
- Sensors: the barometer is on the AOP SPI bus, chip select AOP GPIO 16 next
  to the IMU's 14.
- Modem: StartAck hardware config 0x80000054, the XS Max uses 0x80000051. On
  the XS Max the sw_sdn hog alone leaves the link down. After boot, pulse AP
  GPIO 7 low for 200 ms (0x23c100000 + 7 * 4, 0x72603 to 0x72602 and back),
  then `echo 1 > /sys/bus/pci/rescan`. Our XS Max lost its factory
  calibration with iOS, so its modem only runs in restore mode
  (docs/modem.md).

Two files are still named after the XS Max: the Plasma preset
`apple,d331p.conf` and the PulseAudio profile `d331p.conf`.
