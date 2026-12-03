# Modem

The baseband is an Intel XMM7560 (Apple calls it ICE18) on PCIe port 3,
8086:7560, Gen2 x1. Work so far was done on an iPhone XR (N841AP,
`BOARD=n841`), which has the same wiring as the XS Max. The modem boots to
its run stage from Linux, then its firmware crashes about 90 ms later.

## Sideband

All from `/baseband` and `pci-bridge3` in the ADT.

| Signal | Pin | Note |
|---|---|---|
| bb_on | SMC gP13 | `pwren-gpios` of `port03` |
| sw_sdn | AP GPIO 7 | active low, the ADT flag is wrong. iBoot leaves it low and the modem never asserts CLKREQ# |
| bb_rst | AP GPIO 207 | active low, iBoot leaves the pin off |
| PERST# | AP GPIO 107 | `reset-gpios` |
| CLKREQ# | AP GPIO 102 | muxed by iBoot |
| reset_det | AP GPIO 209 | modem to host |

`t8020-n841.dts` hogs sw_sdn and bb_rst high, so the link comes up at boot.
BAR0 is 4K and BAR2 256 bytes. Never read the BARs through `/dev/mem`: one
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
4. `{0, 0xee, 0xee}`: 76 byte personalization reply, max root packet 3072.
5. u16 length + `bbticket.der`. 1800 byte reply of hashes.
6. u16 0x0ec1.
7. EBL: `{0, 2, 2}` answers `00 aa`, u32 length answers `cc cc`, `ebl.bin`
   answers `5e a5`.
8. Packets `{u32 type, u32 len, payload}` from here. Start (1) from the
   modem, StartAck (2) `{2, 0x10, hwcfg, 0, 0, 0}` with
   hwcfg = product | hardware config << 30, 0x80000054 on the XR.
9. Readfile (3) `{offset, length, name_len, name}`. ELFs go out raw. NVM files
   and `bbcfg.bin` go out as `{u32 1, u32 size}` + data. Without the header
   Done says 0x119. Missing files (calib.nvm, prov.der, bbpac.der, also
   absent on iOS) are the bare header `{1, 0}`.
10. Done (4) with 0x100, DoneAck (5) `{5, 0}`. Stage goes to 0x600DF00D and
    iosm creates `wwan0`, AT and MBIM ports.

The files come from the phone's own iOS install
(`/private/preboot/<hash>/usr/local/standalone/firmware/Baseband/ICE18` and
the bbfs NVM). They are personalized and never go in this repo.

```sh
make kernel
make -C build/linux LLVM=1 ARCH=arm64 -j$(nproc) modules   # iosm.ko
```

Serve `iosm.ko`, `tools/xr-modem/*.sh`, a `bb.list` and the files it names
under `bb/` on port 8003, then run `go.sh` on the phone.

## Runtime crash

About 90 ms after the run stage the modem writes 0x8BADF00D, then
0xBADC0DED, and the link drops about 1.3 s later. iosm's `auto_open=1` opens
every pipe at RUN like Apple's kext does, including the trace pipe. The trace
ends in the CDMA stack: hundreds of `ps_cdma/cp/rlp/rlpe/list.c, line 197`,
then `sprintf_s: Runtime violation` and `ps_cdma/cp/ps/psw/pswconv.c, line
1152`. Earlier it also says `[SEC] Device is virgin` and `CsiSecGetIMEI
failed`.

Not the cause: open or closed pipes, iosm's sleep and feature set messages
(skipped in a test build), the StartAck hardware config.

The CDMA switches are NV items (`cdma_support`, `cdma_config` and others),
but the `static.nvm` payload is compressed or encrypted, so it cannot be
edited without working out that format. The firmware's main CPU is x86.

## Resetting the modem

Do not. Loading iosm on a modem that was warm reset, removed and rescanned,
or retrained resets the whole SoC (watchdog, seen five times). A PERST also
wipes root port 3's bus numbers and windows. Start each modem attempt from a
fresh boot.
