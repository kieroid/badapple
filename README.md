# Bad Apple

Mainline Linux on Apple A12 (T8020) phones. It boots from DFU after the
usbliter8 exploit, and can run [Nura](https://nura.eco) (formerly
postmarketOS) with Plasma Mobile off the internal NVMe.

| [**Device status**](docs/devices.md) | [**Docs**](docs/README.md) | [**Dependencies**](docs/dependencies.md) | [**Credits**](NOTICES.md) |
|:---:|:---:|:---:|:---:|

> [!WARNING]
> Written with help from an LLM, including the reverse engineering of Apple
> firmware, so this is not clean-room work. Human reviewed and tested on real
> hardware.

## Boot Linux from a PC

This runs Linux from RAM and leaves the phone as it was.

1. Check that the host has everything:

   ```sh
   make doctor
   ```

2. Clone m1n1, the kernel and Hoolock's docs into `build/` and patch them:

   ```sh
   make deps
   ```

3. Pull the firmware out of the IPSW. You only do this once per phone model.
   On an XR, add `BOARD=n841` to this and every later `make`. Its files go in
   `build/iboot-n841`.

   ```sh
   make images IPSW=/path/to/unpacked/ipsw IPSW_FILE=/path/to/file.ipsw
   ```

4. If you want the GPU and audio, iBoot needs a ticket for your phone. Put
   it in DFU and ask Apple for one with any `.ipsw` it still signs, then run
   step 3 again:

   ```sh
   make ticket TICKET_IPSW=/path/to/signed.ipsw
   make images IPSW=/path/to/unpacked/ipsw IPSW_FILE=/path/to/file.ipsw
   ```

5. Put the phone in DFU, run usbliter8, move the cable over to the PC and
   boot:

   ```sh
   make boot
   ```

6. Once it's up, the phone shows up as `05ac:4142` with telnet on
   `172.16.42.1`. To run a command on it:

   ```sh
   tools/tsh.py "uname -a"
   ```

## Install Nura

XS Max only for now. The installer refuses other phones.

> [!WARNING]
> This wipes `nvme0n1p2`. If that partition doesn't exist yet, for example
> because iOS is still installed, it repartitions the whole NVMe and iOS is
> gone, and with it the modem's factory calibration, so the modem stops
> working. To get iOS back later you restore the phone in DFU, and Apple only
> lets you install the newest signed version. The restore brings the
> calibration back too.

1. Build Mesa and the Nura root filesystem. `PMOS_PASSWORD` becomes the
   password for `user` on the phone.

   ```sh
   make rootfs
   PMOS_PASSWORD=yourpassword tools/pmos/build.sh
   ```

2. Build `boot.bin`, the kernel image m1n1 loads from the NVMe:

   ```sh
   make bootbin
   ```

3. Boot the phone from the PC, as in step 5 above.

4. In another terminal, serve the repo. Your firewall has to let
   `172.16.42.0/24` reach port 8003.

   ```sh
   python3 -m http.server 8003 --bind 172.16.42.2
   ```

5. Run the installer on the phone:

   ```sh
   tools/tsh.py "wget -qO- http://172.16.42.2:8003/tools/pmos/install.sh | NOW=$(date +%s) sh"
   ```

6. Boot into Nura. From the PC, after usbliter8:

   ```sh
   tools/iboot-boot.sh build/iboot/kernelcache-chainload.img4
   ```

   A [germin8](https://forgejo.toe.quest/kiki/germin8) board skips the PC:
   pick Boot and press RESET.

7. Log in as `user`.

If you hold volume down while it boots, you get a menu of the `.bin` files
on the NVMe. The volume buttons move and the side button boots.

To update the kernel later, run step 2 again and copy `build/iboot/boot.bin`
to the FAT partition. m1n1 picks the newest `.bin` by date, so if you keep a
backup copy, give it an older one.

## Credits

Built on Hoolock Linux, Asahi Linux, Mesa, Nura and more. The full list, with
links and licenses, is in [NOTICES.md](NOTICES.md).

## License

Our code is `GPL-2.0+ OR MIT` (see [LICENSE](LICENSE)). Patches keep the
license of what they patch: `patches/linux` is GPL-2.0, `patches/m1n1` and
`patches/mesa` are MIT.
