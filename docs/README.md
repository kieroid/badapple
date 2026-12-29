# Notes

Registers, gotchas and things that turned out wrong on the Apple A12
(T8020). [devices.md](devices.md) says what works on which phone, and the
[README](../README.md) covers building and installing.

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

1. Power. Pstate 1 and boost aren't used and thermal control is coarse.
   With the screen off the phone still draws about 1.1 W awake and 0.93 W in
   s2idle, because nothing scales DRAM or the fabric. See
   [cpufreq.md](cpufreq.md#power).
2. Chicken bits are set once by m1n1, not per core.
3. The first USB attach fails, but the gadget retries.
4. Touch has no force sensor.
5. GPU render targets live in memory, since we don't know how the tilebuffer
   stores yet. Blending and framebuffer reads start new passes, and a draw
   only gets 14 textures instead of 16. Vulkan has no MSAA and only constant
   descriptor indices.
6. Stereo puts left on the earpiece and right on the bottom speaker. The
   mic gets +30 dB in PulseAudio, since iOS also does the gain in software.
   See [audio.md](audio.md).
7. The AOP firmware boots, but we don't know its sensor protocol, so Linux
   polls the sensor buses itself. See [aop.md](aop.md).
8. Haptics, camera, cellular and HDR do not work.
