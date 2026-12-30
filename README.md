# Bad Apple

Mainline Linux on Apple A12 (T8020) phones. It boots from DFU after the
usbliter8 exploit, and can run [Nura](https://nura.eco) (formerly
postmarketOS) with Plasma Mobile off the internal NVMe.

> [!NOTE]
> This work is moving into [Orchard Linux](https://github.com/OrchardLinux),
> which runs Linux on Apple's A5 to A13 devices. New work happens there.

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
> If iOS is still on the phone, this wipes it. First it copies what only an
> iOS restore brings back to `build/harvest-<serial>/`: the factory
> calibration, which the modem needs, and the modem's settings. Keep that
> folder. It's personal, so don't share it.

1. Build Mesa and the Nura root filesystem. `PMOS_PASSWORD` becomes the
   password for `user` on the phone.

   ```sh
   make rootfs
   PMOS_PASSWORD=yourpassword tools/pmos/build.sh
   ```

2. Put the phone in DFU, run usbliter8, move the cable over to the PC and
   install. Your firewall has to let `172.16.42.0/24` reach port 8003. It
   asks before it wipes anything, and goes straight into Nura when it's done.

   ```sh
   make install
   ```

   Nura gets a root shell on the USB link with no password, for
   `tools/tsh.py`. Anyone with a cable can use it. For a phone you carry
   around, install with `make install NURA_ARGS=` to leave it off.

3. Later boots, from the PC after usbliter8:

   ```sh
   tools/iboot-boot.sh build/iboot/kernelcache-chainload.img4
   ```

   A [germin8](https://forgejo.toe.quest/kiki/germin8) board skips the PC:
   pick Boot and press RESET.

4. Log in as `user`.

If you hold volume down while it boots, you get a menu of the `.bin` files
on the NVMe. The volume buttons move and the side button boots.

To update the kernel later, run `make bootbin` and copy `build/iboot/boot.bin`
to the FAT partition. m1n1 picks the newest `.bin` by date, so if you keep a
backup copy, give it an older one.

## Credits

Built on Hoolock Linux, Asahi Linux, Mesa, Nura and more. The full list, with
links and licenses, is in [NOTICES.md](NOTICES.md).

## License

Our code is `GPL-2.0+ OR MIT` (see [LICENSE](LICENSE)). Patches keep the
license of what they patch: `patches/linux` is GPL-2.0, `patches/m1n1` and
`patches/mesa` are MIT.
