# cpufreq

E 792 to 1572 MHz, P 744 to 2376 MHz, schedutil. `m1n1-0012` hands the CPU
rails to software, `linux-0011` sets the voltage around every switch.

Cluster DVFS blocks are at 0x210e20000 (E) and 0x211e20000 (P): `CMD` at 0x20
(PS1 bits 3:0, PS2 15:12, `SET` bit 25, `BUSY` bit 31), `STATUS` at 0x50. `CMD`
needs 64 bit writes.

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

Frequencies come from the live ADT; the IPSW's are zeroed. iBoot leaves both
clusters at pstate 2.

## Voltage

iBoot leaves the CPU rails ignoring software, so anything above pstate 2
runs on pstate 2's voltage and hangs.

| PMGR | what |
|---|---|
| 0x23b0a0000 | bits 14:8, one per rail: set means software is ignored |
| 0x23b0a000c + 4n | rail n: bits 7:0 the code, bit 31 busy |
| 0x23b0a0020 | P CPU rail |
| 0x23b0a0024 | E CPU rail |

A code is 3.125 mV steps above 375 or 400 mV. Each pstate row (cluster +
0x70000, 0x20 bytes a row) has its code in the first word's top byte. m1n1
clears bits 14:8 and writes each rail's code back. The driver raises the
voltage before the clock and lowers it after.

## Pstate 1

Switching to pstate 1 works, then `BUSY` never clears. Not in the OPP tables.

## Thermal

Two zones, `pcpu-thermal` and `ecpu-thermal`: passive at 85 C, critical at
105 C, cpufreq as the cooling device. A 10 C hysteresis keeps P between 67 and
88 C under full load.

## Scheduling

EAS keeps light tasks on the E cores (capacity 330 of 1024), so KWin and
plasmashell ran there while the P cores idled at 744 MHz, and the UI
stuttered. `CONFIG_UCLAMP_TASK_GROUP` and the pmOS overlay's
`/etc/local.d/uiboost.start` clamp each login session cgroup to at least 40%,
which puts its tasks on P. The same overview animation then takes half the CPU
time, and idle power did not measurably change.

## Boost

Pstate 7 works by hand, 8 reads back as 7. Neither is in the OPP tables:
pstate 7 is 2.5% over pstate 6.

## cpuidle

`linux-0026` is Asahi's downstream `cpuidle-apple` with `apple,t8020` added.
Its second state, CPU PD, sets `CYC_OVRD` bits 25:24 to 3 around WFI, which
powers the core down. The A12 has architectural retention (`AIDR_EL1` bit 2,
it reads 7 on every core) and m1n1 leaves WFI mode 2, the same setup as M1.

Idle cores spend about 85% of their time in CPU PD. With the screen on, the
phone draws about 1.09 W instead of 1.16 W. s2idle goes through the same
states and still resumes.

## Power

`hwmon` shows the SMC's USB input and battery rails (`VP0u`, `IQ0u`, `VQ0B`,
`IQ0B`, 48.16 fixed point). Input power minus battery power is the phone's
draw. The SMC has no `PSTR`.

Measured 2026-12-03 on Plasma Mobile, Wi-Fi up, before GPU DVFS took about
160 mW off idle (see [gpu.md](gpu.md#power)):

| state | draw |
|---|---|
| screen on, idle | 1.35 W |
| screen off | 1.25 W, the same with Plasma stopped or the CPUs at the lowest pstate |
| screen off, display plane disabled | 1.2 W. The driver does this now; a later A/B gave 130 to 150 mW |
| s2idle | 0.93 W, from battery energy over 3.7 h (about 13 h on a full battery) |

So the draw is SoC baseline, not software. Every PMGR domain the DT does not
use is already off; `gfx`, the display pipe, `ans2`, the DRAM controllers
(`mcc`, `dcs0` to `dcs3`) and `pmp` stay on. Nothing scales DRAM and the
fabric, which iOS leaves to the PMP coprocessor; that is the likely rest.
Wi-Fi off saved 40 to 120 mW, Bluetooth off nothing, and `gfx` switched off
(agx not bound, PMGR target 0 with bit 28 cleared) nothing above the
100 mW noise of `pw.sh`.

PMP boots from Linux with Hoolock's T8015 driver plus three A12 steps: bypass
the 16 `dart-pmp` streams (`0x23b300100`, iBSS leaves stale tables), start
the CPU with `0x10` at `0x23bc00044`, and answer READY on endpoint 0x20 with
`1 << 48 | buffer`, a zeroed 0xe400-byte buffer. It replies with an
acknowledgement and logs `PMP started`, but the draw did not change. Its
firmware has a DRAM governor (`pm-dcs-*` thresholds), and iOS's driver sends
no command on its own to enable it, so what turns it on is still unknown.
Its init memory lists two DVFS domains at +0x4000, `SOC` (VMIN, VNOM, VMAX:
606, 684, 778 mV) and `DCS` (731, 843, 962 mV). iOS limits them with PM
command 6 (`1 << 53 | 6 << 44 | domain << 40 | min << 16 | (2 - max)`, from
`_setDVFSStates`), but this firmware's endpoint loop ignores type 2 messages:
pinning both low or high got no reply and no change in draw. Nothing is kept
in the tree.
