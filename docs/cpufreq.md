# cpufreq

E cores run 792 to 1572 MHz, P cores 744 to 2376 MHz, with schedutil.
`m1n1-0012` hands the CPU rails to software, and `linux-0011` sets the
voltage around every switch.

Cluster DVFS blocks are at 0x210e20000 (E) and 0x211e20000 (P). `CMD` is at
0x20 (PS1 bits 3:0, PS2 15:12, `SET` bit 25, `BUSY` bit 31), `STATUS` at
0x50. `CMD` needs 64 bit writes.

| pstate | E | P |
|---|---|---|
| 1 | 528 MHz | 504 MHz |
| 2 | 792 MHz | 744 MHz |
| 3 | 1056 MHz | 1176 MHz |
| 4 | 1308 MHz | 1704 MHz |
| 5 | 1572 MHz | 2136 MHz |
| 6 | | 2376 MHz |
| 7 | | 2436 MHz, boost |
| 8 | | 2496 MHz, boost |

Frequencies come from the live ADT, since the IPSW's are zeroed. iBoot
leaves both clusters at pstate 2.

## Voltage

iBoot leaves the CPU rails ignoring software, so anything above pstate 2
runs on pstate 2's voltage and hangs.

| PMGR | what |
|---|---|
| 0x23b0a0000 | bits 14:8, one per rail. A set bit means software is ignored |
| 0x23b0a000c + 4n | rail n, with the code in bits 7:0 and busy in bit 31 |
| 0x23b0a0020 | P CPU rail |
| 0x23b0a0024 | E CPU rail |

A code is 3.125 mV steps above 375 or 400 mV. Each pstate row (cluster +
0x70000, 0x20 bytes a row) has its code in the first word's top byte. m1n1
clears bits 14:8 and writes each rail's code back. The driver raises the
voltage before the clock and lowers it after.

## Pstate 1

Switching to pstate 1 works, then `BUSY` never clears. Not in the OPP
tables.

## Thermal

Two zones, `pcpu-thermal` and `ecpu-thermal`: passive at 85 C, critical at
105 C, cpufreq cooling. A 10 C hysteresis keeps P between 67 and 88 C under
full load.

## Scheduling

EAS kept KWin and plasmashell on the E cores (capacity 330 of 1024) while P
idled at 744 MHz, and the UI stuttered. `CONFIG_UCLAMP_TASK_GROUP` and the
Nura overlay's `badapple-uiboost.service` clamp `user.slice` cgroups to at
least 40%, which moves them to P. The overview animation takes half the CPU
time, idle power unchanged.

## Boost

Pstate 7 works by hand, 8 reads back as 7. Neither is in the OPP tables:
pstate 7 is only 2.5% over pstate 6.

## cpuidle

`linux-0026` is Asahi's downstream `cpuidle-apple` with `apple,t8020` added.
Its second state, CPU PD, sets `CYC_OVRD` bits 25:24 to 3 around WFI, which
powers the core down. The A12 has architectural retention (`AIDR_EL1` bit 2,
reads 7 on every core) and m1n1 leaves WFI mode 2, the same setup as M1.

Idle cores spend about 85% of their time in CPU PD. With the screen on, the
phone draws about 1.09 W instead of 1.16 W. s2idle goes through the same
states and still resumes.

## Power

`hwmon` shows the SMC's USB input and battery rails (`VP0u`, `IQ0u`, `VQ0B`,
`IQ0B`, 48.16 fixed point). Input minus battery power is the phone's draw.
The SMC has no `PSTR`.

Measured 2026-12-03 on Plasma Mobile, Wi-Fi up, before GPU DVFS took about
160 mW off idle (see [gpu.md](gpu.md#power)):

| state | draw |
|---|---|
| screen on, idle | 1.35 W |
| screen off | 1.25 W, the same with Plasma stopped or the CPUs at the lowest pstate |
| screen off, display plane disabled | 1.2 W. The driver does this now. A later A/B gave 130 to 150 mW |
| s2idle | 0.93 W, from battery energy over 3.7 h (about 13 h on a full battery) |

So the draw is SoC baseline, not software. Unused PMGR domains are off.
`gfx`, the display pipe, `ans2`, the DRAM controllers (`mcc`, `dcs0` to
`dcs3`) and `pmp` stay on. Likely the rest is that nothing scales DRAM and
the fabric, which iOS leaves to PMP. Wi-Fi off saves 40 to 120 mW. Bluetooth
off and `gfx` off (agx unbound, PMGR target 0, bit 28 clear) save nothing
above `pw.sh`'s 100 mW noise.

PMP boots with Hoolock's T8015 driver plus three A12 steps: bypass the 16
`dart-pmp` streams (`0x23b300100`, iBSS leaves stale tables), start the CPU
with `0x10` at `0x23bc00044`, and answer READY on endpoint 0x20 with
`1 << 48 | buffer` (zeroed, 0xe400 bytes). It logs `PMP started`, but the
draw doesn't change.

Its firmware has a DRAM governor (`pm-dcs-*` thresholds) that iOS's driver
never turns on directly, so the trigger is unknown. Init memory +0x4000
lists DVFS domains `SOC` (VMIN, VNOM, VMAX 606, 684, 778 mV) and `DCS` (731,
843, 962 mV). iOS limits them with PM command 6
(`1 << 53 | 6 << 44 | domain << 40 | min << 16 | (2 - max)`,
`_setDVFSStates`), but this firmware ignores type 2 messages: no reply, no
change. Not in the tree.
