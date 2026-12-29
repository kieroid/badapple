# Display

| ADT | address | Linux |
|---|---|---|
| `disp0` | 0x230000000 | `apple-h11p` (`linux-0007`) |
| `mipi-dsim` | 0x230400000 | `adp-mipi` |
| `mipi-dsim/lcd` | | `panel-summit` |
| Acorn display PMU | 0x2a on i2c3 | none |

## Pipe registers

GenPipe starts at 0x50000, with 0x8000 per plane.

| offset | what |
|---|---|
| 0x50004 | bit 31 enable. Cleared with the screen off, the fetch costs about 140 mW |
| 0x5001c | format word |
| 0x50030 | surface address, low 32 bits |
| 0x50060 | stride |
| 0x50080 | size, `w << 16 \| h` |
| 0x50094 | commit, `0x101` for plane 0 |
| 0x52000 + n*0x808 | gamma tables |

- Writes only land through the mirror at 0x230200000.
- No DART, so buffers must be contiguous and in DRAM.

## The driver

`apple-h11p` reads mode and stride from the pipe, takes over from simpledrm,
and flips by writing the surface and committing. It needs
`PD_FLAG_DEV_LINK_ON` on its power domains, or the panel goes black when
simpledrm lets go.

Flips complete on the vblank interrupt, AIC 287 (ADT `interrupts` index 2).
Completing them at commit, as the first version did, broke KWin's frame
pacing and animations stuttered.

| offset | what |
|---|---|
| 0x45818 | status, write 1 to clear. Bit 20 once per frame (iOS's vblank), 21 and 10 with it, bit 3 underrun |
| 0x4581c | enable. iBoot leaves 0x8 and iOS sets 0xc0180c08 |

iOS hooks five disp0 lines (indices 0, 2, 3, 4, 6) to one handler. With bit
20 enabled only index 2 fires.

```text
disp0_busif -> disp0_fe -> disp0_be -> mipi_dsi
                                    -> disp0_gp0 -> disp0_gp1 -> disp0_ppp -> disp0_hilo
```

iBoot leaves XRGB2101010. The driver writes the format word on every flip,
so userspace gets XRGB8888.

| word | result |
|---|---|
| 0x03dc8000 | XRGB2101010, iBoot's |
| 0x017c8000 | RGBX8888 |
| 0x057c8000 | XRGB8888 |

Bits 24-25 are the pixel size, 26-27 the channel order and 13-20 a swizzle.

HDR is EDR: no PQ or HLG mode, content is drawn below full code with the
brightness up. Brightness past 2047 isn't found yet.

## Color

iBoot zeroes the color blocks and turns on only WPC, with the ADT's
`primary-calibration-matrix`. Colors looked faded next to iOS, so the driver
adds 1.4x saturation, picked by eye.

| offset | block |
|---|---|
| 0x60000 | blend. 0x60004 = 1 is single layer passthrough |
| 0x64000 | CM. Mode at 0x64004: bit 0 on, bit 3 matrix (0x64008 offsets, 0x64014 3x3, 0x64038 offsets), bit 6 3D LUT at 0x68000, bit 9 1D LUT at 0x70000, bit 11 1D LUT at 0x7240c |
| 0x78000 | WPC. 3x3 at 0x7801c, 16 bit s3.12 |
| 0x7c000 | PRC |
| 0x80000 | dither |
| 0xb0000 | PCC |

- iOS loads a 17x17x17 3D LUT per panel vendor (`color-accuracy-index`) and
  brightness (100 to 650 nits). They're near identity on gray.
- WPC takes new values live. Turning on CM mode bit 3 live stalls the pipe on
  solid red until reboot.

## Brightness

```sh
echo 2047 > /sys/class/backlight/230400000.dsi.0/brightness
```

DCS 0x51, 11 bit level, 139 to 2047. iBoot leaves 740. The panel driver
starts at 1023 and resends the level whenever the display turns on.

### LCD phones

The XR's LCD has no panel driver. Its two backlight controllers sit behind
DWI at 0x23b200000, and mainline's `apple-dwi-bl` drives them through the
command registers at +0x80 (the T8015 layout). The 11 bit level reads back,
so the driver starts where iBoot left it. `apple-h11p` takes a `backlight`
instead of a `panel` and blanks by turning it off. The LCD gets no DSI
commands.

```sh
echo 1023 > /sys/class/backlight/23b200080.backlight/brightness
```

## Notch

Corner radius 117, notch from x 308 to 934, 90 high. Plasma Mobile reads a
device preset named after the DT compatible (`plasma-mobile-device-presets`
in tools/pmos/overlay, see [devices.md](devices.md)): a 132 px (44 pt)
status bar and 15 px side padding. Plasma's status bar ignores the presets'
`statusBarCenterSpacing`, so there's no notch gap. The battery percentage is
off to keep the icons right of the notch. The home screen uses icon size 60
and 6 rows (`tools/pmos/home`).

## Debugging

- Keep simpledrm on the console while testing.
- A lit, frozen screen after the power button means the CRTC blanked but the
  pipe kept scanning out. Only DCS display off (panel-summit `.disable`) makes
  it dark. Brightness 0 only dims.
- From the m1n1 proxy, power `disp0`, `dart-disp0` and `mipi-dsim` first.
  Don't scan: 0x230100000 faults, and so does part of 0x40000 to 0x50000.
- ramoops doesn't work, since iBSS clears DRAM every boot.
