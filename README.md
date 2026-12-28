# Bad Apple

Mainline Linux on Apple A12 (T8020) phones, with [Nura](https://nura.eco)
(formerly postmarketOS) and Plasma Mobile on the internal NVMe. Boots from
DFU, through a jig or a PC.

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

| Host tool | For |
|---|---|
| `clang`, `ld.lld` | kernel and m1n1 |
| Rust with `rust-src` | m1n1 |
| `dtc`, `cpp` | `make check` |
| `python3` | `tools/` |
| `git`, `curl`, `unzip` | `make deps`, `make initramfs` |
| `ipsw` | the IPSW and img4 |
| `irecovery` | recovery mode |
| `pmbootstrap`, sudo | building Nura |
| [germin8](https://forgejo.toe.quest/kiki/germin8) on a Waveshare RP2350-USB-A | pwned DFU, booting without a PC |

And the IPSW for your phone (see [devices](docs/devices.md)).

## Build and boot

```sh
make deps     # clone the trees, apply patches/
make images IPSW=/path/to/unpacked/ipsw IPSW_FILE=/path/to.ipsw
make boot     # build the rest and boot
```

`BOARD=` picks the phone, see [devices](docs/devices.md). `make images` runs once;
`IPSW_FILE` is the `.ipsw` itself, for the wifi firmware.

For the GPU and audio, first run `make ticket TICKET_IPSW=/path/to/signed.ipsw`
with the phone in DFU: iBoot loads coprocessor firmware only with a ticket
for your phone.

To boot: put the phone in DFU on the jig, hold BOOTSEL for a second to run
only the exploit, move the cable to the PC and run `make boot`.

The phone shows up as `05ac:4142` with telnet on `172.16.42.1`.
`tools/tsh.py "cmd"` runs one command.

## Install Nura

1. Build the image and the boot file:

   ```sh
   make rootfs && PMOS_PASSWORD=... tools/pmos/build.sh
   make bootbin BOOTARGS="earlycon console=tty0 ignore_loglevel cma=64M hl_rd=nvme"
   ```

2. Boot the plain ramdisk with `make boot`, then serve the repo:

   ```sh
   python3 -m http.server 8003 --bind 172.16.42.2
   ```

3. Install. This erases `nvme0n1p2`:

   ```sh
   tools/tsh.py "wget -qO- http://172.16.42.2:8003/tools/pmos/install.sh | NOW=$(date +%s) sh"
   ```

Log in as `user`, with the password given to `build.sh`.

Booting Nura:

- No PC: pick Boot on the jig and press RESET.
- From a PC: run `tools/iboot-boot.sh build/iboot/kernelcache-chainload.img4`
  after the exploit.
- Hold volume down at boot for a menu of the `.bin` files. Volume buttons
  move, the side button boots.

`hl_rd=nvme` hands over to Nura; without it the phone stops in the ramdisk
shell.

To update the kernel, copy a new `build/iboot/boot.bin` to the FAT partition.
m1n1 boots the newest `.bin` by date, so give a backup an older one.

## License

`GPL-2.0+ OR MIT`, see [LICENSE](LICENSE). `patches/linux-*` are GPL-2.0,
`patches/m1n1-*` MIT. Dependencies are in [NOTICES.md](NOTICES.md).
