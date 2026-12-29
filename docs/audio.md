# Audio

Stereo at 48 kHz, left on the earpiece and right on the bottom speaker, as
iOS does in landscape, through PulseAudio or `aplay -D hw:0,0 -c 2`. The
bottom microphone records mono. "Speaker Playback Volume" sets both amps. The
codec runs from boot, the amps only while a stream is open. Patches
`linux-0015` to `linux-0017`.

| piece | where |
|---|---|
| SIO, DMA coprocessor | 0x236400000, firmware `SmartIOFirmware_ASCv2.im4p` as `siof` |
| MCA | 0x238400000, 6 clusters 0x800 apart; DMA adapters 0x238300000 |
| NCO | 0x23b044000, 5 channels |
| codec cs42l75 | spi3, reset AOP GPIO 20 |
| earpiece amp cs35l27 | i2c2 at 0x40, reset GPIO 136 |
| bottom speaker amp cs35l27 | AOP i2cm1 at 0x40, reset AOP GPIO 15 |

## SIO

MCA DMA goes through SIO, not ADMAC. Its firmware needs the TSS ticket, see
[boot.md](boot.md). SIO touches the audio, SPI and UART shims from its
interrupt path, so `ps_audio`, `ps_spi_p` and `ps_uart_p` stay on (found by
dr1408 for Project Cascadia).

Use the 16.6.1 SIO firmware even when the ticket is for a newer iOS. iBoot
doesn't check its digest, and newer SIO firmware crashes on the first stream
with a write fault. `make ticket` only reads the manifest, so a zip
holding `BuildManifest.plist`, `Restore.plist` and empty files for the paths
it lists is enough.

## MCA

Cluster registers as on M1, 0x800 apart. The selector fields, from iOS
`AppleMCA2Switch`:

| register | field |
|---|---|
| 0x004 bits 2:0 | clock generator source: 0 NCO, 1 + n pin n; enable is 0x000 bit 0 |
| 0x104 | sync generator source: n + 1 clock generator n, 7 + n pin n |
| 0x304, 0x504 bits 18:16 | TX sync select |
| 0x600 bits 3:0 | pin output enables: MCLK, BCLK, LRCK, DOUT |
| 0x604 bits 11:8 | pin clock source |
| 0x608 | pin data source, `1 << 2 * cluster` for TXA |

The earpiece bus is pin 0, clocked by the codec. We copy iOS's `mca2a`
(`syncGen-config` "syn0 pin0"). Cluster 0's clock generator takes pin 0's bit
clock, its sync generator follows pin 0 (source 7), and cluster 2's TX syncs
to it. Sync on the clock generator (source 1) starts each stream at a random
frame phase. Asahi's consumer setup (sync from `BIT(port)`) never moves the
DMA. Changing any of this mid-stream hard-hangs the phone.

A port drives its MCLK pin from PMGR MCK n, which follows NCO n. NCO enable
is bit 31. The codec's MCLK1 is pin 0, the amp's MCLK pin 2, both at
12 MHz. The codec passes MCLK straight through as BCLK, so 12 MHz with a 250
bit frame gives 48 kHz.

## Codec

Apple's SPIv2 framing: `80 a0 a1 a2` address, `81 n0 n1` count, `c6`/`c4`
read bytes or words, `b5`/`b2` write, status polls until `(st & 0x50) ==
0x50` for reads, `& 0x90` for writes. Chip ID 42 a7 50 at 0x0.

| register | what |
|---|---|
| 0x5 | MCLK control, 0 runs the core on MCLK1 |
| 0x10000 | bit 0 power down all, bit 1 PCM bus |
| 0x10009 | ASP SDIN/SDOUT enables, 3 << 2 (n - 1) for ASP n |
| 0x20000 + 6 (n - 1) + 5, + 6 | ASP n master 0x38, 0x82 |
| 0x410000, 0x420000, 0x430000 | ASP1..3 TX: + ch slot (bits), + 10 + ch config (width, bit 2 enable), + 0x14 data pins (4) |
| 0x440000, 0x450000, 0x460000 | ASP1..3 RX, same layout |
| 0x320000 + ch | ASP1 TX source; ASP n RX ch c is 0x1e + 10 (n - 1) + c |
| 0x10001 | CLP control: bit 5 DSP reset, bits 1:0 mode (1 load, 2 ready) |
| 0x2001a | CLP state |

Pin 0 is the codec's ASP3. ASP1 is a separate bus from the codec to both
amps. The earpiece amp reads bit 16 and the bottom amp bit 0. The bottom amp
takes its bit clock from ASP2, which carries no data. iOS plays in MCA slots
12 and 13, which land on ASP3 RX ch 8 and 9. The driver routes ch 8 to ASP1 TX
ch 0 at bit 16 (0x320000 = 0x3a) and ch 9 to ASP1 TX ch 1 at bit 0 (0x320001
= 0x3b). A TX source write only takes effect when its channel is enabled
after it.

MCA's slot 12 starts at the codec's bit 191, one before 16 x 12, for ASP3 RX
and TX. At 192, playback is one bit off, so it's 6 dB hot and samples above
half scale wrap. A loopback shows it: with ASP3 TX ch 0 fed from ASP3 RX ch 8
(0x320014 = 0x3a), a 1000 amplitude tone records as 2000 at 192 and 1000 at
191.

L and R used to swap on about one stream in six. SIO starts its DMA late, so
the serializer could start on an empty FIFO and put the first sample in slot
13. Like iOS's `fifoZeroFill`, mca.c now fills the DMA adapter's FIFO (+0xc,
level +0x8) with whole frames of zeros before TX starts. Frames a stopped
stream leaves behind stay there, because draining them made every later
stream swap.

The bottom microphone (imic, AIN1) goes through high performance ADC1
(`imic-mic` 1) to ASP3 TX ch 0 at slot 12. There's no analog gain. iOS's
`_configureADC` only powers the ADCs (0x10003), and the gain it writes
(0x140002, 0x140005) belongs to the low power SP ADCs (`hawking-adc` 5, 6).
iOS amplifies in software, so Linux does too.

Speech at 30 cm is about -67 dBFS. The Nura overlay sets the PulseAudio
source to +30 dB (`default.pa.d/badapple-mic.pa`), which puts speech near
-33 dBFS with peaks at -6. PulseAudio probes fallback mappings one direction
at a time, so the board's profile (`d331p.conf`, picked by udev) names both
and adds a "Speakers and mic" profile.

SIO takes one channel config per boot. Once PulseAudio opens capture as S16,
an S32 open fails with -EBUSY.

iOS routes the earpiece through the codec's speaker protection (CLP) instead.
`routing-source_clp_asp_tx` is `59 58 1e 1f ...`, so the amp's slot (bit 16,
`slot-config` 0x10) carries the CLP output `0x58`.

The CLP firmware is `HapticsFirmware` in `Firmware/D331P_CallanFirmware.im4p`
(PRAM0/1 0x800000/0x801000, XRAM0/1 0x810000/0x811000). It needs a 24 MHz
second MCLK from the AOP's MCA (`mckE`), which the AP can start alone: PS
0x23d284098 = `0xf`, 0x23d240008 = 0x80100000, 0x24a870600 = 1. Then the CLP
loads and enables (0x2001a = 4). Plain playback doesn't need it. Reading an
AOP block while it's clock gated (0x244) hangs the phone.

## Amps

Both are CS35L27 rev B0 with the same setup. The bottom one sits on the AOP's
I2C, which Linux drives while the AOP is stopped. It gets no MCLK from the
AP, so its PLL runs from ASP2's BCLK (REFCLK 0x3000 = `0x650`). iOS's AOP firmware
drives it as amp "btm ".

Volume is 0x5000 bits 10:0, signed, in 0.125 dB steps. iOS writes 0x7fd
(-0.375 dB), and 0x760 measured 21 dB down. The ALSA control sets both amps in
0.5 dB steps from -64 dB.

CS35L41-style registers from iOS `AppleCS35L27Amp`: block enables 0x2008,
REFCLK 0x3000 (`0x655`, MCLK at 12 MHz), router 0x7000 (8 is ASP RX1), ASP RX
slot 0x7230 and TX slots 0x7210..0x7218 in bits, global enable 0x2000. Status
0x2810 to 0x2824.

Block enables are `0x5300090d` from iOS's default power blocks, plus 0x400
for the PCM path. Bit 0 is the amp itself. The kext's cached default
`0x0700090a` leaves it off and the amp silent with no fault bits.

This part is rev B0 (register 0x4). iOS loads PAC firmware from the kext into
it (0xe08000), but playback works without it. Memory playback (0x6800..,
samples at 0xe08000, trigger 0x2034) plays with no ASP at all, so you can
test the amp on its own.

## Haptics

Not working. The Taptic Engine is `arc`, with its EEPROM (serial) at 0x50 on
AP `i2c0` and a third CS35L27 amp at I2C 0x43 (`SPUApp` `spkamp-config_arc`,
laid out like `btmspk` at 0x40). The AOP firmware runs the amp, click
waveforms included, and the codec's CLP (`HapticsFirmware` 2.19.0) drives the
actuator, apparently over PDM (`actuator-pdm-routing`). iOS reports the resonance
(`ModuleF0`) as 131 Hz.

Under jailbroken iOS 15.1 (reads through a `kcall` kernel load gadget), a
vibration writes the codec over SPI, puts audio on AOP pins 36 to 39 and
raises AOP pin 40.

Power is the blocker. With `i2c0` on, neither 0x50 nor 0x43 answers on any
bus. AOP pins 40 and 47 (board table index 7, raised by the AOP
haptics code) and AP pin 112 change nothing. The `arc` amp has no reset pin,
and no SMC or PMU function in the ADT mentions haptics. It's not an SMC
switch either. Under iOS (`AppleSMC` opened with
`com.apple.private.applesmc.user-access` plus `AppleSMCClient` in the
`iokit-user-client-class` exception), only currents and temperatures among
681 keys change during a vibration. Compared with Linux, only `AOPs` (0x31 on
iOS, 0 here) looks related, and the SMC refuses writes to `AOPe`. Something
that runs with the AOP, or iOS at boot, must power it.
