# Devices

All A12 (T8020) phones share the SoC code. A board needs its own device tree
in `dts/` and is picked with `BOARD=`.

| Phone | Identifier | Board | `BOARD=` | Device tree |
|---|---|---|---|---|
| iPhone XS Max | iPhone11,6 | D331pAP | `d331p` (default) | `t8020-d331p.dts`, full |
| iPhone XR | iPhone11,8 | N841AP | `n841` | `t8020-n841.dts`, minimal |

Use the IPSW for your identifier. Other A12 phones (XS, iPad mini 5, iPad
Air 3) have no device tree yet.

## Features

- :white_check_mark: works
- :x: does not work yet
- :heavy_minus_sign: not in that board's device tree yet
- untested: should work from the shared device tree, not tried

| Feature | XS Max | XR |
|---|---|---|
| Boot, console, USB gadget | :white_check_mark: | :white_check_mark: |
| NVMe boot with a menu, Nura | :white_check_mark: | untested |
| Display, brightness | :white_check_mark: | framebuffer only |
| Touch | :white_check_mark: | :heavy_minus_sign: |
| SMP, cpufreq, cpuidle, thermal | :white_check_mark: | untested |
| Battery, buttons, poweroff, s2idle | :white_check_mark: | untested |
| Wifi, Bluetooth | :white_check_mark: | :heavy_minus_sign: |
| GPU: GLES 3.0, Vulkan, OpenCL | :white_check_mark: | untested |
| Audio: speakers, earpiece, mic | :white_check_mark: | :heavy_minus_sign: |
| Barometer, compass, light, proximity, IMU | :white_check_mark: | :heavy_minus_sign: |
| Modem, to its run stage | untested | :white_check_mark: |
| Haptics, camera, cellular, HDR | :x: | :x: |

## Board differences

- XR: display, touch and UART Bluetooth differ from the XS Max. Project
  Cascadia's `t8020-n841.dts` has them.
- XR: the barometer is on the AOP SPI bus, not I2C.
- XR: the modem's StartAck hardware config is 0x80000054.
- XS Max files: touch firmware `D331p_Multitouch.im4p`, Plasma preset
  `apple,d331p.conf`, PulseAudio profile `d331p.conf`.
