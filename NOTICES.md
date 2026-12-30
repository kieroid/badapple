# Third party notices

Nothing third party is vendored here. The build fetches what it needs into
`build/`, which git ignores. `patches/` keeps the license of what it patches.

## Fetched by the build

| Component | Source | License | Used for |
|---|---|---|---|
| m1n1 | [HoolockLinux/m1n1](https://github.com/HoolockLinux/m1n1), a fork of [AsahiLinux/m1n1](https://github.com/AsahiLinux/m1n1) | MIT | bootloader |
| Linux | [HoolockLinux/linux](https://github.com/HoolockLinux/linux) | GPL-2.0 | kernel |
| Hoolock docs | [HoolockLinux/docs](https://github.com/HoolockLinux/docs) | MIT, `binaries/Pongo.bin` has its own | 16K kernel config, IM4M templates |
| Mesa | [mesa/mesa](https://gitlab.freedesktop.org/mesa/mesa) | MIT | GPU drivers, `make rootfs` |
| Alpine Linux packages | [alpinelinux.org](https://alpinelinux.org) | each package's own | the ramdisk, the Mesa sysroot, Nura's disk tools |
| Rust | [rust-lang.org](https://www.rust-lang.org) | MIT OR Apache-2.0 | Rusticl, `make rootfs` |
| wayland-scanner | [wayland/wayland](https://gitlab.freedesktop.org/wayland/wayland) | MIT | `make rootfs` |
| pmbootstrap | [nura/pmbootstrap](https://gitlab.nura.eco/nura/pmbootstrap) | GPL-3.0 | building Nura |
| pmaports | [nura/pmaports](https://gitlab.nura.eco/nura/pmaports) | each package's own | Nura's packages |

## Used, not fetched

| Component | Source | License | Used for |
|---|---|---|---|
| usbliter8 | [Paradigm Shift](https://ps.tc/pages/blog-usbliter8.html), run by the user | see that project | the DFU exploit |
| germin8 | [kiki/germin8](https://forgejo.toe.quest/kiki/germin8), a fork of usbliter8 | MIT | optional boot board |
| ipsw | [blacktop/ipsw](https://github.com/blacktop/ipsw) | MIT | unpacking IPSWs, img4 |
| libirecovery | [libimobiledevice/libirecovery](https://github.com/libimobiledevice/libirecovery) | LGPL-2.1 | recovery mode |
| idevicerestore | [libimobiledevice/idevicerestore](https://github.com/libimobiledevice/idevicerestore) | LGPL-3.0 | `make ticket` |

Apple's firmware comes out of your own IPSW at build time and never leaves
`build/`.

## Code taken or followed

- `patches/linux/linux-0026-cpuidle-apple.patch` carries Asahi Linux's
  `drivers/cpuidle/cpuidle-apple.c`
  ([AsahiLinux/linux](https://github.com/AsahiLinux/linux), GPL-2.0 OR MIT)
  with the A12 added.
- `patches/linux/linux-0034-iosm-startup-timer.patch` is BLT's iosm fix from
  [Orchard Linux](https://github.com/OrchardLinux/linux) (3376d2c9dc23),
  GPL-2.0, with its original author and message.
- The order `tools/iboot-boot.sh` sends images in comes from
  [HoolockLinux/remote_boot](https://github.com/HoolockLinux/remote_boot)
  (BSD-3-Clause).
- `tools/iboot-image4-patch.py` finds its callback by the `EKEY` literal,
  like [HoolockLinux/hBootPatcher](https://github.com/HoolockLinux/hBootPatcher)
  (MIT). No code is copied from it.
- The older Trussh/usbliter8 has no license file, so nothing is taken from
  it.

## Prior work

Beyond the code above, their findings saved a lot of time:

- [Asahi Linux](https://asahilinux.org), whose Apple drivers much of this
  builds on.
- [Hoolock Linux](https://github.com/HoolockLinux), mainline Linux on iPhones
  and iPads, and the base of this tree.
- [Orchard Linux](https://github.com/OrchardLinux), Linux on the XR. Its
  touch and Bluetooth bring-up is cited in the XR's device tree and the touch
  driver. Its notes found why the modem died after 5 minutes (L1.2).

## Ours

`tools/`, `dts/`, `docs/` and the patches' own code are ours, under
[LICENSE](LICENSE). `include/dt-bindings/` holds copies of Linux headers,
which keep their own SPDX identifiers.
