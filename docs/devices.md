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
- untested: the shared device tree should cover it, nobody has tried
- other text: how far it got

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

Where the XR differs from the XS Max:

- Display: an LCD with no panel driver. The pipe scans out as on the XS Max
  without `disp0_hilo`, which iBoot leaves off. Brightness and blanking go
  through the DWI backlight, see docs/display.md.
- Wifi: a BCM4357 on the yodak island. With `BOARD=n841` the build picks its
  firmware.
- Touch: powered by the Chestnut display PMU (register 0x05 bit 4 only) and
  the SMC switches `rBK3` and `gP00`. It has the older bootloader, see
  docs/touch.md.
- Bluetooth: on UART1, not PCIe, at 1.5 Mbaud (iOS uses 3). It loads the USI
  patchram, the module our XR has. A Murata XR loads the same file, whose
  config block may not suit its radio (untested).
- GPU: the same G11P with the same firmware. It needs a ticket for this
  phone, as audio does.
- Audio: wired as on the XS Max. Needs a ticket for this phone, see
  docs/audio.md.
- Sensors: the barometer sits on the AOP SPI bus instead of I2C, chip select
  AOP GPIO 16 next to the IMU's 14.
- Modem: wants 0x80000054 as the StartAck hardware config, the XS Max
  0x80000051. On the XS Max the sw_sdn hog alone leaves the link down: after
  boot, pulse AP GPIO 7 low for 200 ms (0x23c100000 + 7 * 4, 0x72603 to
  0x72602 and back), then `echo 1 > /sys/bus/pci/rescan`. Our XS Max lost
  its factory calibration with iOS, so its modem only runs in restore mode
  (docs/modem.md).

A few files are named after the XS Max board: the Plasma preset
`apple,d331p.conf` and the PulseAudio profile `d331p.conf`.
