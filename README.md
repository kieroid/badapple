# Bad Apple

Mainline Linux on Apple A12 (T8020) phones, with [Nura](https://nura.eco)
(formerly postmarketOS) and Plasma Mobile on the internal NVMe. Boots from
DFU after the usbliter8 exploit.

Supported phones and what works on each: [devices](docs/devices.md).
Hardware notes: [docs](docs/README.md).

Written with help from an LLM, including the reverse engineering of Apple
firmware, so this is not clean-room work. Human reviewed and tested on real
hardware.

## What works

Display, touch, USB, NVMe, SMP, cpufreq, wifi, Bluetooth, GPU (GLES 3.0,
Vulkan, OpenCL), audio and sensors. Not yet: haptics, camera, cellular.
Details per phone in [devices](docs/devices.md).

## You need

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
| the IPSW for your phone ([devices](docs/devices.md)), unpacked and as a `.ipsw` | firmware |

`make doctor` checks all of this, and the phone, and says what to run next.

## Boot Linux from a PC

The phone runs Linux from RAM. Nothing on it changes.

1. Check the host:

   ```sh
   make doctor
   ```

2. Clone and patch m1n1, the kernel and the Hoolock docs into `build/`:

   ```sh
   make deps
   ```

3. Extract what the phone needs from the IPSW. Once per phone model. Add
   `BOARD=n841` for the XR ([devices](docs/devices.md)):

   ```sh
   make images IPSW=/path/to/unpacked/ipsw IPSW_FILE=/path/to/file.ipsw
   ```

4. For the GPU and audio: put the phone in DFU and fetch a ticket from
   Apple, once per phone. Any `.ipsw` Apple still signs for it works. Then
   rerun step 3:

   ```sh
   make ticket TICKET_IPSW=/path/to/signed.ipsw
   make images IPSW=/path/to/unpacked/ipsw IPSW_FILE=/path/to/file.ipsw
   ```

5. Put the phone in DFU, run usbliter8, move the cable to the PC, then:

   ```sh
   make boot
   ```

6. The phone comes up as `05ac:4142` with telnet on `172.16.42.1`:

   ```sh
   tools/tsh.py "uname -a"
   ```

## Install Nura

> [!WARNING]
> This erases `nvme0n1p2`. On a disk without that partition, such as one
> that still has iOS, it repartitions the whole NVMe and iOS is gone.

1. Build Mesa and the Nura root filesystem. `PMOS_PASSWORD` is the
   password for the phone's `user`:

   ```sh
   make rootfs
   PMOS_PASSWORD=yourpassword tools/pmos/build.sh
   ```

2. Build `boot.bin`, which m1n1 loads from the NVMe:

   ```sh
   make bootbin BOOTARGS="earlycon console=tty0 ignore_loglevel cma=64M hl_rd=nvme"
   ```

3. Boot the phone from the PC (step 5 above).

4. In a second terminal, serve the repo to the phone. Your firewall must
   let `172.16.42.0/24` reach port 8003:

   ```sh
   python3 -m http.server 8003 --bind 172.16.42.2
   ```

5. Install:

   ```sh
   tools/tsh.py "wget -qO- http://172.16.42.2:8003/tools/pmos/install.sh | NOW=$(date +%s) sh"
   ```

6. Boot Nura. From the PC, after usbliter8:

   ```sh
   tools/iboot-boot.sh build/iboot/kernelcache-chainload.img4
   ```

   With germin8, no PC: pick Boot and press RESET.

7. Log in as `user`.

Hold volume down at boot for a menu of the `.bin` files on the NVMe: volume
buttons move, the side button boots. To update the kernel, rerun step 2 and
copy `build/iboot/boot.bin` to the FAT partition. m1n1 boots the newest
`.bin` by date, so give a backup copy an older one.

## License

`GPL-2.0+ OR MIT`, see [LICENSE](LICENSE). `patches/linux-*` are GPL-2.0,
`patches/m1n1-*` MIT. Dependencies are in [NOTICES.md](NOTICES.md).
