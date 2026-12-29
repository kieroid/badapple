# SoC

## Reading the ADT

```sh
ipsw extract --pattern 'DeviceTree.*' -o work <ipsw>
ipsw img4 im4p extract -o build/adt.bin \
    work/*/Firmware/all_flash/DeviceTree.<board>ap.im4p
cd build/m1n1/proxyclient
../../venv/bin/python -c '
from m1n1.adt import load_adt
adt = load_adt(open("../../adt.bin", "rb").read())
for c in adt["/arm-io/usb-complex"]:
    print(c._path, [hex(c.get_reg(i)[0]) for i in range(len(c.reg))])'
```

Raw `reg` is an offset from the parent. `get_reg()` gives the real address.

## Addresses

| Block | Address | IRQ | Notes |
|---|---|---|---|
| uart0 | 0x235200000 | 386 | iBoot `debug-console` |
| usb-complex | 0x239000000 | | PHY at +0x60 |
| usb-device | 0x239100000 | 451 | dwc2 |
| dart-usb | 0x239900000 | 454 | all three USB controllers |
| pmgr | 0x23b000000 | | `pmgr1,t8020` |
| aic | 0x23b100000 | | |
| gpio | 0x23c100000 | 95 to 101 | 222 pins |
| aop-gpio | 0x24a820000 | 176 to 182 | 52 pins |
| pmgr_mini | 0x23d200000 | | |
| wdt | 0x23d2b0000 | 232 | |
| spmi | 0x23d180700 | | PMU at slave 0xf |
| smc | 0x23e400000 | 253 to 256 | |
| i2c3 | 0x23501c000 | 411 | Acorn display PMU at 0x2a |
| spi1 | 0x235104000 | 396 | touch |
| disp0 | 0x230000000 | | display pipe |
| mipi-dsim | 0x230400000 | | DSI host |
| cluster 0 (E) | 0x210000000 | | 4x Tempest, 2 MB L2 |
| cluster 1 (P) | 0x211000000 | | 2x Vortex, 8 MB L2 |
| sgx | 0x204000000 | 339 to 342, 351, 354 | GPU, G11P |
| gfx-asc | 0x206400000 | 347 to 350 | GPU coprocessor |

`dts/t8020-pmgr.dtsi` comes from `make pmgr DT=<DeviceTree im4p>`.

## CPUs

A CPU's `reg` is `MPIDR_EL1 & 0xffffff`: 0x0 to 0x3 for E, 0x10100 and
0x10101 for P. The ADT drops Aff2, which makes m1n1 drop every CPU node.

`ID_AA64MMFR0_EL1` reads 0xf0100001, so 16K and 64K pages but no 4K. Android
images built for 4K (Waydroid's) can't run, and there's no EL2 for a 4K
guest.

## AIC

- `ps_aic` needs `apple,always-on`, or genpd turns it off and no interrupts
  arrive.
- `AIC_WHOAMI` reads 4 on the boot CPU. `linux-0003` maps it.
- `TARGET_CPU` takes `BIT(AIC_WHOAMI)`.
- There are 1024 interrupts. Reading 0x4200 aborts.

## SMP

All six cores work. That needed:

- the CPU start block at pmgr + 0xd4000 (`m1n1-0008`)
- the real MPIDRs in the DT
- CPU and CPM power domains always-on
- A12 chicken bits (`m1n1-0009`)
- `apple,t8015-aic` first, for fast IPIs

CPU hotplug doesn't work with spin-table.

## Die temperature

`linux-0006`, `drivers/hwmon/apple-soc-temp.c`.

| sensors | base | registers |
|---|---|---|
| 0 to 4, SoC | 0x23b288000 | 32 bit, 0x4000 apart |
| 5 to 7, P cluster | 0x211e30000 | 64 bit at 0x0, 0x40, 0x200 |
| 8, E cluster | 0x210e30000 | 64 bit at 0x0 |

The low 16 bits are the temperature in 1/64 degrees. Sensor 2 reads zero, so
it's skipped.

## Suspend

s2idle works from the shell's Suspend, and the power button wakes it. genpd
turns off every domain whose devices are suspended, and counts a driver with
no PM callbacks as suspended. The GPU, display, GPIO, i2c3, SPI and serial
drivers have none and came back reset (the GPU firmware for good), so their
domains are always on. Wifi stays in D0 (see wireless.md).
