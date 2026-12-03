# AOP

The always-on processor runs the motion and proximity sensors (`accel`,
`gyro`, `compass`, `pressure`, `prox` under `iop-aop-nub`) and, for the codec,
a 24 MHz MCLK. The AOP stays stopped; Linux drives the sensor buses itself.

## Firmware

`Firmware/AOP/aopfw-iphone11aop.im4p`, sent as `aop.img4` with the TSS
ticket. iBoot marks the nub `pre-loaded` and adds `segment-ranges`
(physical, DART address, size):

| segment | where | DART address |
|---|---|---|
| `__TEXT` | AOP SRAM 0x24ae00000 | 0x1000000 |
| `__DATA` | AOP SRAM 0x24aebe000 | 0x10be000 |
| `__ETEXT` | DRAM | 0x116b000 |
| `__OS_LOG` | DRAM | 0xfd000000 |

The CPU is left stopped.

## Registers

| what | where |
|---|---|
| ASC | 0x24a400000, CPU control +0x44, T8015 mailbox at +0x8000 |
| firmware window | 0x24a050000, `0x4ae00001`: CPU address 0 is the SRAM |
| `dart-aop` | 0x24ac10000, `dart,t8020`, streams 0 and 15, no power gates |

iOS `AppleA7IOP` starts it with `+0x4000` and `+0xc00` = 0x1111, `+0x4004`
and `+0xc04` = 1 then 0x1000, `+0x4020` bit 0, then CPU control bit 4.
Before that it asks the DART mapper to go active. On A12 the PPL programs
DARTs (`pmap_iommu_ioctl` 0x8028, 0x8027) and can lock their registers.

`dart-aop` reads all zeros from the AP and the first write hard-hangs it, so
the AOP cannot reach its DRAM segments yet.

## Sensors without the AOP

With the AOP stopped, Linux drives its two I2C masters itself. They are the
same PA Semi block as the AP's, polled because their interrupts go to the AOP.

| bus | master | power | parts |
|---|---|---|---|
| `aop_i2c0` | 0x24a854000 | `ps_aop_i2cm0` 0x84088 | 0x29 light, 0x33 unknown, 0x58 proximity |
| `aop_i2c1` | 0x24a858000 | `ps_aop_i2cm1` 0x84090 | 0x0e compass, 0x40 bottom amp, 0x76 barometer |

- Both masters sit under `ps_aop_31` (0x840b0), which the AOP firmware turns on
  with them. Reading an AOP block while its domain is gated hangs the SoC.
- The nodes are `aop-i2c@`, not `i2c@`: m1n1 disables every `i2c@` node that
  is missing from `/arm-io`, and these live under the AOP in the ADT.
- The bottom amp answers only with AOP GPIO 15 high.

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
4155 counts on this phone), so userspace needs its own calibration. Use
`i2c_transfer` for the data: the PA Semi adapter has no SMBus block reads.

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

Apple's BMI282 (a BMI262 variant) on the AOP SPI master, `linux-0028`
(`bmi282`, IIO). No datasheet: the start sequence is the AOP firmware's
(BMI262.cpp), the rest was measured.

- The master at 0x24a850000 is the legacy Samsung block that touch also uses
  (`linux-0010`), polled. Its power domain is 0x84068.
- iBoot muxes AOP pins 0, 2 and 4 to it; pin 2 is MISO. Chip select is AOP
  GPIO 14, an output iBoot leaves high. Pin 13 is the IMU interrupt (unused).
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
up reads -1 g on Y), so the DT has no mount-matrix and Plasma rotates the
screen. The firmware streams frames through the sequencer from 0x2d; that FIFO
is not used.
