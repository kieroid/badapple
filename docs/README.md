# Notes

Registers, gotchas, and things that turned out wrong, for the Apple A12
(T8020). What works on which phone: [devices.md](devices.md). How to build
and install: the [README](../README.md).

| Note | Covers |
|---|---|
| [devices.md](devices.md) | supported phones, features per phone, board differences |
| [dependencies.md](dependencies.md) | host tools, what each is for |
| [boot.md](boot.md) | boot chain, image4 patch, pwned DFU, NVMe boot, m1n1 patches |
| [soc.md](soc.md) | ADT, addresses, CPUs, AIC, SMP, die temperature, suspend |
| [usb.md](usb.md) | console, USB gadget, DART, PHY |
| [nvme.md](nvme.md) | NVMe over ANS2 |
| [smc.md](smc.md) | battery, buttons, poweroff |
| [display.md](display.md) | display pipe, formats, color, brightness, notch |
| [touch.md](touch.md) | touch controller, SPI, firmware, power off |
| [cpufreq.md](cpufreq.md) | DVFS, voltage, thermal, cpuidle, power draw |
| [wireless.md](wireless.md) | PCIe, wifi, Bluetooth |
| [gpu.md](gpu.md) | GPU firmware, MMU, jobs, kernel driver |
| [gpu-shaders.md](gpu-shaders.md) | compute, ISA, Mesa state, images |
| [gpu-graphics.md](gpu-graphics.md) | graphics state, tilebuffer, tiling heap |
| [gpu-vulkan.md](gpu-vulkan.md) | Honeykrisp, test results, running the tests |
| [audio.md](audio.md) | SIO, MCA, codec, speaker amps, microphone, haptics |
| [aop.md](aop.md) | always-on coprocessor and its sensors |
| [modem.md](modem.md) | XMM7560 baseband, flashless boot, runtime crash |
| [debugging.md](debugging.md) | tips and corrections |

## Known gaps

1. Power: pstate 1 and boost unused, coarse thermal control. Screen off the
   phone draws about 1.1 W awake and 0.93 W in s2idle: nothing scales DRAM
   and the fabric. See [cpufreq.md](cpufreq.md#power).
2. Chicken bits are set once by m1n1, not per core.
3. The first USB attach fails; the gadget retries.
4. Touch has no force sensor.
5. GPU render targets live in memory (tilebuffer stores unknown): blending
   and framebuffer reads start new passes, and a draw gets 14 textures, not
   16. Vulkan has constant descriptor indices only and no MSAA.
6. Stereo is left on the earpiece, right on the bottom speaker. The mic gain
   is +30 dB in PulseAudio, as iOS does it in software. See
   [audio.md](audio.md).
7. The AOP firmware boots, but its sensor protocol is unknown, so Linux
   drives the sensor buses itself, polled. See [aop.md](aop.md).
8. Haptics, camera, cellular and HDR do not work.
