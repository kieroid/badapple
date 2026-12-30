# Modem

The baseband is an Intel XMM7560 (Apple calls it ICE18) on PCIe port 3,
8086:7560, Gen2 x1. The wiring is shared across A12 phones. The modem boots
from Linux and stays up.
No calls or data yet. Apple's firmware turns AT off, so that needs an ARI
client.

## Sideband

Everything here comes from `/baseband` and `pci-bridge3` in the ADT.

| Signal | Pin | Note |
|---|---|---|
| bb_on | SMC gP13 | `pwren-gpios` of `port03` |
| sw_sdn | AP GPIO 7 | active low, the ADT flag is wrong. iBoot leaves it low and the modem never asserts CLKREQ# |
| bb_rst | AP GPIO 207 | active low, iBoot leaves the pin off |
| PERST# | AP GPIO 107 | `reset-gpios` |
| CLKREQ# | AP GPIO 102 | muxed by iBoot |
| reset_det | AP GPIO 209 | modem to host |

The board DT hogs sw_sdn and bb_rst high, so the link comes up at boot.
BAR0 is 4K and BAR2 256 bytes. Never read the BARs through `/dev/mem`. One
nGnRnE read of BAR2 hung the SoC. Let iosm map them.

## Boot

The modem is flashless and personalized. The host sends the signed PSI, the
DRAM training data, the ticket, the EBL, and then every image the EBL asks
for. The protocol comes from iOS 16.6.1 `libBBUpdaterDynamic` and
`libKTLDynamic`. linux-0022 adds a raw boot pipe to iosm in debugfs, and
`tools/xr-modem/bbload.sh` speaks the protocol over it with busybox.

1. PSI: write `psi_ram.bin`. ROM exit 0x10, stage 0xFEEDBEEF.
2. Read u16 mode, 0x1ce is secure.
3. MRC: `{u32 len, u16 0x20, u16 xor}` + `mrc.dat`. 12 byte reply, u32 at 8
   is 1 when the data is accepted.
4. `{0, 0xee, 0xee}` gets a 76 byte personalization reply, max root packet
   3072.
5. u16 length + `bbticket.der`. 1800 byte reply of hashes.
6. u16 0x0ec1.
7. EBL: `{0, 2, 2}` answers `00 aa`, u32 length answers `cc cc`, `ebl.bin`
   answers `5e a5`.
8. Packets `{u32 type, u32 len, payload}` from here. Start (1) from the
   modem, StartAck (2) `{2, 0x10, hwcfg, cookie, 0, 0}` with
   hwcfg = product | hardware config << 30, per board
   ([devices.md](devices.md)). cookie is 0. Without calibration, 0x52535452
   ("RSTR"), the restore cookie, hides the crash, see Runtime.
9. Readfile (3) `{offset, length, name_len, name}`. ELFs go out raw. NVM files
   and `bbcfg.bin` go out as `{u32 1, u32 size}` + data. Without the header
   Done says 0x119. A missing file is the bare header `{1, 0}`. Only
   bbpac.der is missing on iOS too.
10. Done (4) with 0x100, DoneAck (5) `{5, 0}`. Stage goes to 0x600DF00D and
    iosm creates `wwan0`, AT and MBIM ports.

The images come from the `ICE18` baseband bundle in an iOS restore image.
They are personalized and never go in this repo:

- `psi_ram.bin`: Apple signs it per device. The harvest's `preboot.tar` has
  the signed one and `bbticket.der`. Ask TSS
  (`gs.apple.com/TSS/controller?action=2`, the baseband tags of libtatsu)
  with BbChipID 0x5e, BbGoldCertId, BbSNUM and BbNonce, then stitch the
  returned blob over the end of the PSI like idevicerestore does. The cert id
  is bytes 0x16..0x19 of the boot ROM's hello, big endian. BbSNUM is the 12
  raw bytes at +0x0a. The nonce comes from the personalization reply (step 4)
  at +0x14, 20 bytes, but only when the unsigned `restorepsi.bin` runs as the
  PSI. It doesn't change between boots.
- `bbticket.der`: the BasebandFirmware ticket from the same TSS answer.
- `mrc.dat`: the modem's own DRAM training, 1024 bytes. Without it the first
  boot trains and the loader saves the result.
- `calib.nvm` and `prov.der`: the factory calibration and provisioning. iOS
  reads them from the FDR items `bbcl` (served whole) and `bbpv` in
  `/private/var/hardware/FactoryData/System/Library/Caches/com.apple.factorydata/`,
  named `<item>-0000005E-<SNUM>`. Wiping iOS loses them, and only an iOS
  restore gets them back from Apple. `make install` saves them first, in
  `hardware.tar` under `build/harvest-<serial>/`. iOS keeps that volume
  unencrypted, so Linux reads it with a read-only APFS module.
- `static.nvm` and `dynamic.nvm`: the modem's settings. iOS keeps them in its
  baseband volume (`baseband-data.tar` in the harvest, with `mrc.dat`). The
  NVM sync below pulls them from a running modem.

```sh
make kernel
make -C build/linux LLVM=1 ARCH=arm64 -j$(nproc) modules   # iosm.ko
```

`tools/xr-modem/bundle.sh build/harvest-<serial>` fills `build/modem` with
`iosm.ko`, `go.sh`, `bbload.sh`, the ARI tools, a `bb.list` and the files it names under
`bb/`, from what `make install` saved. Keep them under `build/`, which git
ignores, since the `bb/` files are personal. Then, from a fresh boot:

```sh
python3 -m http.server 8003 --bind 172.16.42.2 -d build/modem &
tools/tsh.py "wget -qO- http://172.16.42.2:8003/go.sh | sh"
```

## Runtime

Without calibration the modem crashes about 90 ms after the run stage
(0x8BADF00D, `[SEC] Device is virgin`). The RSTR cookie hides that. With
`calib.nvm`, `prov.der`, the NVM files and cookie 0 the crash is gone.

The modem also has to sleep. A health monitor in its firmware (`ice_abcc`)
takes it down when it hasn't slept for 300 s, and the link drops about 320 s
after the run stage. It only sleeps with the link in ASPM L1.2, as
[Orchard Linux](https://github.com/OrchardLinux/orchard/pull/795) found.
`iosm` asks for all L1 substates at probe and gives the modem iOS's LTR
latency, 0x1008 (linux-0022). It warns `no ASPM L1.2` when that fails.
Its startup timer also has to stop once the IPC runs, or it reads the modem
hundreds of times a second (linux-0034, from Orchard).

Replaying iOS's 134 boot requests (`tools/xr-modem/replay.py`) also kept the
modem up without L1.2. Neither half of them alone did.
Message names come from [ARIstoteles](https://github.com/seemoo-lab/aristoteles).

The firmware lists its channels as
`ARI= USB2 PCIE0; AT= USIF1 USB0 PCIE2 RUE[0-1]`. There is no MBIM channel.

- `wwan0xmmrpc0` carries ARI, Apple's binary RPC. Frames start with
  `de c0 7e ab`, then two little endian words: group id in bits 3..8 and
  payload length in bits 17..31 of the first, message id in bits 6..15 of the
  second. Each TLV has a u32 header, id << 1 | length << 18.
- `wwan0at0` takes writes and never answers. `wwan0at1` fails to open.
- AT over ARI is `CsiIceAtExtReq` (group 0x3e, message 0x115) with a 0xc0c
  byte TLV 1: the command in 0xc00 bytes, then u32 length, timeout in ms and
  0. Every command answers `AT interface is disabled`, in restore and normal
  mode. The firmware's AT terminal is off, so data and calls need an ARI
  client like iOS's CommCenter.

`tools/xr-modem/atari.py` sends AT commands this way.

## NVM sync

iOS saves the modem's NVM at shutdown over ARI, group 0x3e. The order
matters. Without the first message the snapshot never answers.

| message | what |
|---|---|
| 0x10d | TLV 1 = 2, shutdown |
| 0x106 | register, TLV 1 = 1 |
| 0x107 | snapshot, answers status and the number of updates |
| 0x109 | next update: an 80 byte `+FPI:` record, file id at 0x24 (1 static, 2 dynamic), size at 0x44 |
| 0x104 | read 3072 bytes of it |
| 0x108 | ack the update |

`tools/xr-modem/nvmsync.py /dev/wwan0xmmrpc0 OUTDIR` does this.

## Resetting the modem

Don't. Loading iosm on a modem that was warm reset, removed and rescanned,
or retrained resets the whole SoC through the watchdog (seen five times). A PERST also
wipes root port 3's bus numbers and windows. Start each modem attempt from a
fresh boot.
