# AOP

The always-on processor runs the motion and proximity sensors (`accel`,
`gyro`, `compass`, `pressure`, `prox` under `iop-aop-nub`) and, for the codec,
a 24 MHz MCLK. `aop-t8020` (`linux-0030`) boots its firmware, but nothing
talks to it yet, so the node is off and Linux drives the sensor buses itself.

## Sensor buses

The AOP's I2C masters are the same PA Semi block as the AP's, its SPI master
the legacy Samsung block touch uses. All polled: their interrupts go to the
AOP.

| bus | master | power | parts |
|---|---|---|---|
| `aop_i2c0` | 0x24a854000 | `ps_aop_i2cm0` 0x84088 | 0x29 light, 0x33 unknown, 0x58 proximity |
| `aop_i2c1` | 0x24a858000 | `ps_aop_i2cm1` 0x84090 | 0x0e compass, 0x40 bottom amp, 0x76 barometer |
| `aop_spi0` | 0x24a850000 | `ps_aop_spi0` 0x84068 | IMU, chip select AOP GPIO 14 |

- All three sit under `ps_aop_31` (0x840b0). Reading an AOP block while its
  domain is gated (0x244) hangs the SoC.
- The I2C nodes are `aop-i2c@`, not `i2c@`: m1n1 disables every `i2c@` node
  missing from `/arm-io`, and these live under the AOP in the ADT.
- iBoot muxes the pins. The bottom amp answers only with AOP GPIO 15 high.
- The firmware drives the masters through sequencers at 0x24a840000,
  0x24a844000 and 0x24a848000, which Linux leaves alone.
- Use `i2c_transfer` for multi-byte reads: the adapter has no SMBus block
  reads.

### Barometer

Apple's BMP284 at 0x76, `linux-0023` (a `bmp284` variant of the `bmp280`
driver). It mixes two Bosch generations:

| what | where |
|---|---|
| ID | 0x80 = 0xe4, 0x81 = 0x28 (0xd0 reads 0) |
| calibration | 22 bytes at 0x8c, BMP380 layout and maths |
| control | BMP280: 0xf4 oversampling and mode, 0xf5 filter, 0xf3 status |
| data | 0xf7 pressure, 0xfa temperature, 24-bit little endian like the BMP380 |

The AOP firmware also writes 0xf2 = 1, 0xf1 = 1, 0xf0 = 0 and 0xef = 7; the
readings are right without them. On the XR the barometer is on the AOP SPI
bus instead.

### Compass

ALPS HSCDTD602A ("Moly") at 0x0e, `linux-0024` (`hscdtd602a`, IIO). No
datasheet; the start sequence is the AOP firmware's, the rest was measured.

| reg | use |
|---|---|
| 0x00, 0x01 | ID 0xdd, 0x40 (0x02 revision) |
| 0x16 | 0x40 on, 0xc0 standby |
| 0x14, 0x15 | 7 and 4 at start, meaning unknown |
| 0x17 | 0x24 continuous, 0x20 idle |
| 0x1c | temperature, s16 big endian, unscaled |
| 0x1e, 0x20, 0x22 | X, Y, Z, s16 big endian |
| 0x6f | six s8 cross-axis terms (x 0.0005), not applied |

Scale is about 0.1 uT per count: a sphere fit over a full turn gives 487
counts for Lubbock's 48.8 uT. The hard-iron offset is large (about 1077, 650,
4155 counts on this phone), so userspace needs its own calibration.

### Light sensor

Apple CT721 ("IceFish") at 0x29, `linux-0025` (`ct721`, IIO). No datasheet;
registers follow the AOP firmware (ALSCT721.cpp).

| reg | use |
|---|---|
| 0xa4 | ID, 0xf8 in the top six bits; 0xe1 low bits 3 means CT723 |
| 0xe3 | four-byte serial |
| 0x86 | 4, written once at start |
| 0x87 | gain, 8 by default |
| 0x88 | integration time, (256 - n) x 2.78 ms, 0x24 by default |
| 0x89 | 0x23 on, 0 off |
| 0x8a | status (bit 1 new data, bit 2 saturated), then six u16 LE channels |

Reading 0x8a clears the sample, so the driver keeps the last valid one. Raw
counts only: iOS turns them into lux with a 220-byte calibration per phone
that is not in the ADT. Which channel sees which colour is not known yet:
channels 0 and 5 always read about the same, and channel 4 reads highest.
With the defaults, a bright lamp close to the phone saturates channels 1, 3
and 4 at 65535.

### Proximity

ST VL62L0 ("Doppler", a time of flight sensor) at 0x58, `linux-0029`
(`vl62l0`, IIO). No datasheet and no firmware upload: the start sequence
and the calibration follow the AOP firmware (VL62L0.cpp).

| reg | use |
|---|---|
| 0x00, 0x01 | ID 0xd0, revision (0x12 here) |
| 0x05 | 4 NVM access, 1 self check, 9 idle |
| 0x2d, 0x2e, 0x2f | NVM window: word address, strobe 0 then 1, read 4 bytes |
| 0x36 | 18 calibration bytes, the NVM's 0x24 inverted |
| 0x48, 0x4e, 0x54 | SPAD enables, 6 bytes each |
| 0x66 | laser drive step |
| 0x6d | 2 bytes, 00 15 for the threshold search, 00 0d to run |
| 0x70, 0x71 | ff 16 starts one scan |
| 0x76 | result: six u32 BE counters, then two u24 |
| 0x94 | status, bits 1 and 3 when a scan is done |
| 0x9a | u32 BE reading for the threshold search |

- The oscillator must be on (0x71, 0x14, 0x0c, 0xc5, then 0x09 = 0x1a)
  before the NVM reads anything but its last word.
- SPADs: NVM 0x36 marks good SPADs, 0x43 bits 7:6 pick a bank to invert,
  0x45 (0x58 before revision 0x27) says how many to enable, in a fixed order.
- The laser step starts at NVM 0x42 bits 7:3 plus 0x43 bits 5:0 and moves
  until 0x9a crosses 0x180; this unit lands on 27 or 28.
- The second counter is the return signal: about 300 with nothing in front,
  about 28000 with a palm on the glass. The DT sets the near level to 2000,
  which iio-sensor-proxy reads from `in_proximity_nearlevel`.
- iOS runs a Doppler and Face ID coexistence algorithm on top. Not ported.

### Accelerometer and gyro

Apple's BMI282 (a BMI262 variant) on `aop_spi0`, `linux-0028` (`bmi282`,
IIO). No datasheet: the start sequence is the AOP firmware's (BMI262.cpp),
the rest was measured.

- AOP pins 0, 2 (MISO) and 4 are the bus, GPIO 14 the chip select, which
  iBoot leaves high. Pin 13 is the IMU interrupt, unused.
- Reads are `0x80 | reg` then data, no dummy byte; registers auto increment.
  The firmware reads the ID once and throws the result away first.

| reg | use |
|---|---|
| 0x00, 0x01 | ID 0xe4; 0x08 BMI262, 0x0c BMI282 |
| 0x05 | 12-byte serial |
| 0x11, 0x18, 0x1a, 0x1b, 0x14, 0x16 | start: 0x10, 3, 2, 8, 7, 0x44 |
| 0x17 | 0x30 accel and gyro on, 0 off |
| 0x1d | unknown, drifts by thousands of counts at rest |
| 0x1f | accel X, Y, Z, s16 LE, 1024 counts per g |
| 0x25 | gyro X, Y, Z, s16 LE, 16.4 counts per dps |

The accel scale is from three still poses, the gyro scale from a quarter
turn. The chip's axes already match what iio-sensor-proxy expects (portrait
up reads -1 g on Y), so the DT has no mount-matrix. The firmware streams
frames through the sequencer from 0x2d; that FIFO is not used.

## Firmware

`Firmware/AOP/aopfw-iphone11aop.im4p` from 16.6.1, a Mach-O without symbols.
`make images` unpacks it to `/lib/firmware/apple/aop-iphone11.bin` in the
initramfs. iBoot can preload it too, but only with a ticket, so Linux loads it:

| segment | goes to | AOP address |
|---|---|---|
| `__TEXT` | AOP SRAM 0x24ae00000 | 0x1000000 |
| `__DATA` | AOP SRAM 0x24aebe000 | 0x10be000 |
| `__ETEXT` | DRAM, `dart-aop` IOVA 0 | 0x116b000 |
| `__MISC` | not loaded: the AP registers the firmware uses | |

| what | where |
|---|---|
| ASC | 0x24a400000, CPU control +0x44 (bit 4 runs it), status +0x48 |
| mailbox | 0x24a408000, T8015 style, IRQs 189 to 192 |
| `dart-aop` | 0x24ac00000, `dart,t8020`, streams 0 and 15, IRQ 204 |

To enable it, set the `aop` node to okay and the AOP I2C and SPI nodes to
disabled. It boots in about 1.7 s and logs over RTKit syslog. It finds the
proximity sensor and the light sensor.

- SRAM takes 32-bit non-posted stores only. Wider or posted writes reset the
  SoC.
- `__ETEXT` must sit at IOVA 0. The firmware's static map (0x1104f18) has
  physical address 0 for it. Anywhere else, it takes an SError on its first
  static constructor.
- `__MISC` lists `{u64 address, u64 size}`: PMGR 0x23d240000, 0x23d284000,
  0x23d29c030, 0x23d2b4000, 0x23d2c0014, plus 0x22b44c000 and 0x23e430000. The
  firmware reaches them through `dart-aop` stream 0, with the address cut to
  32 bits. Map each one there 1:1. iOS uses bypass stream 15 with DAPF
  filters at 0x24ac04000 instead. That is not needed here.
- The patchbay in `__DATA` is packed `{fourcc reversed, u32 size, value}`. Only
  `PRNG` and `ECID` matter. With `ECID` 0 the firmware panics with
  `PRNG !patchbay`. iBoot also fills `CpAd`, `WrAd`, `SOCR` and `DEVf`, but
  the firmware boots without them.
- No doorbell, timebase or PMGR setup is needed.
- The reset vector writes 0xcafe4b0b to `_rtk_power` (0x1120fc8) on every
  boot. It is not a suspend marker.
- A running AOP is left alone. Stopping and restarting it does not work.
- Debugging: the AOP's D-cache hides its state from the AP. Crash records are
  the count at 0x111ff78, the type at 0x111ffd0 and the frame at 0x111ffd8
  (pc +0x100, ESR +0x338, FAR +0x328). To see them, patch the `wfi` sites
  (0x1085b08, 0x1002030, 0x1002450, 0x10024d0, 0x10024dc) to branch to the
  set/way clean at 0x1002060. Turning the cache off breaks its LSE atomics.

## Endpoints

The firmware lists RTKit endpoints 0x20 to 0x33, one per service. iOS's
`AppleSPU` speaks to them. Messages carry a type in bits 55:48:

| type | from | meaning |
|---|---|---|
| 0x80 | AOP | hello, payload 8, sent on 0x33 once the endpoints are started |
| 0xa0 | AP | hello reply, payload 0 |
| 0x89 | AOP | buffer request: tag in bits 15:0, size `(msg >> 10) & 0x3fffc0` |
| 0xa1 | AP | buffer reply: IOVA in bits 47:0 |
| 0x8a to 0x8c | AOP | ring update on buffer `tag`: offset `(msg >> 10) & 0x3fffc0`, size `(msg >> 26) & 0x3fffc0` |
| 0x85 | AOP | one on every endpoint after the buffers are set up |
| 0xc3 | AOP | protocol version mismatch |

Answering the hello and the buffer requests is enough for the firmware to
start its services. It logs `AOP IS READY`, starts audio and voice trigger,
and tries the Taptic Engine's amp (`amp_arc`), whose ID read fails as it does
from Linux. Nothing reads the rings yet.

`AppleSPU` also fills patchbay keys from ADT properties and boot-args, for
example `pARC` from `pmu-arc-reset` and `pxen` from `enable-doppler`. The XS
Max ADT has none of these properties.
