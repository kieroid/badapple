# Dependencies

What the PC needs. `make doctor` checks these, and the phone too, and tells
you what to run next.

| What | For |
|---|---|
| `clang`, `ld.lld` | kernel and m1n1 |
| Rust with `rust-src` | m1n1 |
| `dtc`, `cpp` | the device tree |
| `python3`, `git`, `curl`, `unzip`, `cpio` | `tools/`, fetching the trees |
| [`ipsw`](https://github.com/blacktop/ipsw) | unpacking the IPSW, img4 |
| `irecovery` | recovery mode |
| `idevicerestore` | `make ticket`, for GPU and audio |
| `meson`, `ninja`, LLVM with libclc and the SPIR-V translator | `make rootfs` (Mesa) |
| sudo | `tools/pmos/build.sh` (Nura) |
| [usbliter8](https://ps.tc/pages/blog-usbliter8.html) on an RP2040 or RP2350 board wired to the phone's USB lines | pwned DFU |
| [germin8](https://forgejo.toe.quest/kiki/germin8), optional | booting Nura with no PC |
| the IPSW for your phone ([devices](devices.md)), unpacked and as a `.ipsw` | firmware |
