# PCIe, wifi and Bluetooth

`apcie,t8020` has the T8103 register layout. The tunables are only in the live
ADT, which m1n1 exports as `/dev/mtd1`. `m1n1-0013` sets up the controller.

| port | device | PERST# | CLKREQ# | DART |
|---|---|---|---|---|
| 2 | BCM4377 wifi and Bluetooth | GPIO 106 | GPIO 101 | `dart-apcie2` |
| 3 | baseband | GPIO 107 | GPIO 102 | `dart-apcie3` |

- Port n's PHY glue is at rc + 0x88000 + 0x4000 n, so the DT gives `phy2`.
- `dart-apcie2` has one SID and no RID table. `linux-0012` skips the table
  when it reads back empty.
- Wifi REG_ON is SMC key `gP0e` (`pwren-gpios`, `linux-0012`), Bluetooth power
  `gP09` (a DT hog).

## BCM4377

Revision B2, module USI, island `geniek`. `tools/bcmfw.py` renames iOS
16.6.1's firmware files to what `brcmfmac` and `hci_bcm4377` ask for. m1n1
fills in MAC addresses, antenna SKU and calibration.

## Wifi

- `linux-0014` leaves both protection bits off on 4K page DARTs, which read
  `NO_WRITE` as no read. That killed the firmware on its first transmit.
- The sysfs firmware fallback is off, or the missing `regulatory.db` stalls
  boot for 60 s.
- Nura connects with NetworkManager. The plain ramdisk needs `iw`,
  `wpa_supplicant` and a `udhcpc` script brought in.
- `CONFIG_BRCMDBG` with `brcmfmac.debug=0x108000` puts the firmware console in
  dmesg.
- Suspend: the firmware never takes the D3 request (`h2d 1`, through the
  config space mailbox or doorbell 1), and suspend fails with -EIO.
  `linux-0021` keeps the BCM4377 in D0 instead (`PCI_DEV_FLAGS_NO_D3`).
  Protocol 7 firmware may want the request on the control ring; not tried.

## Bluetooth

`linux-0013`:

- makes the beamforming blob optional, the 4377 has none
- writes the high word of the context address to BAR2 `0x200490`, not
  `0x200450`
- wakes the chip before the bootstage read: write 1 to BAR0 `0x154`, wait
  25 us, up to four times

Bluetooth works, pairing included.

Reading the Bluetooth BARs after a failed probe takes the phone down.

## Bluetooth on UART

Phones with a BCM4357 put Bluetooth on UART1 instead, driven by `hci_bcm`
(`linux-0033`). `gP09` is then its `shutdown-gpios`, not a hog.

- The patchram is not a file. `tools/bcmfw.py` cuts it out of
  `usr/sbin/BlueTool`, which holds one per board and module vendor.
- iOS runs the link at 3 Mbaud. From the 24 MHz reference clock the UART
  only reaches 1.5 Mbaud, so that is `max-speed`. At 3 Mbaud the chip and
  the UART disagree and every frame after the switch is garbage.
- `linux-0033` adds the chip's placeholder address, `43:47:b1:00:1f:ac`, to
  the ones `btbcm` replaces with `local-bd-address` from m1n1.
- `BT_WAKE` is driven active low, going by the ADT's GPIO flags.
