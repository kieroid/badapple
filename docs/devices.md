# Devices

The SoC code is shared by every A12 (T8020) phone. Each board just needs its
own device tree in `dts/`, and you pick it with `BOARD=`.

| Phone | Identifier | Board | `BOARD=` | Device tree |
|---|---|---|---|---|
| iPhone XS Max | iPhone11,6 | D331pAP | `d331p` (default) | `t8020-d331p.dts`, full |
| iPhone XR | iPhone11,8 | N841AP | `n841` | `t8020-n841.dts`, minimal |

Grab the IPSW that matches your identifier. The other A12 devices (XS,
iPad mini 5, iPad Air 3) don't have a device tree yet.

## Features

- :white_check_mark: works
- :x: does not work yet
- :heavy_minus_sign: not in that board's device tree yet
- untested: the shared device tree should cover it, nobody has tried

| Feature | XS Max | XR |
|---|---|---|
| Boot, console, USB gadget | :white_check_mark: | :white_check_mark: |
| NVMe boot with a menu, Nura | :white_check_mark: | untested |
| Display, brightness | :white_check_mark: | framebuffer only |
| Touch | :white_check_mark: | :white_check_mark: |
| SMP, cpufreq, cpuidle, thermal | :white_check_mark: | untested |
| Battery, buttons, poweroff, s2idle | :white_check_mark: | untested |
| Wifi | :white_check_mark: | :white_check_mark: |
| Bluetooth | :white_check_mark: | :white_check_mark: |
| GPU: GLES 3.0, Vulkan, OpenCL | :white_check_mark: | untested |
| Audio: speakers, earpiece, mic | :white_check_mark: | :white_check_mark: |
| Barometer, compass, light, proximity, IMU | :white_check_mark: | :heavy_minus_sign: |
| Modem, restore mode only | :white_check_mark: | :white_check_mark: |
| Haptics, camera, cellular, HDR | :x: | :x: |

## Board differences

The XR's display, touch and Bluetooth (over UART) are wired differently from
the XS Max; Project Cascadia's `t8020-n841.dts` has them. Its LCD runs on the
framebuffer iBoot sets up. Its wifi is a BCM4357 on the yodak island; with
`BOARD=n841` the build picks its firmware. Touch is powered by the Chestnut
display PMU (register 0x05 bit 4 only) and the SMC switches `rBK3` and `gP00`,
and has the older bootloader in docs/touch.md. Its Bluetooth uses the USI
patchram, the module ours has; a Murata XR loads it too, with USI's config
block, which may not suit its radio (untested). Its barometer sits on the AOP
SPI bus instead of I2C, and its modem wants 0x80000054 as the StartAck
hardware config, the XS Max 0x80000051.

A few files are named after the XS Max board: the Plasma preset
`apple,d331p.conf` and the PulseAudio profile `d331p.conf`.
