#!/bin/sh
# One shot after a fresh boot: fetch, load iosm, boot the modem. The host
# serves build/modem: iosm.ko, bbload.sh, bb.list and bb/, see docs/modem.md.
S=http://172.16.42.2:8003
cd /root
for f in iosm.ko bbload.sh; do busybox wget -qO $f $S/$f; done
# fresh every time: /root outlives a new bundle, and a cut-off download
rm -rf bb; mkdir bb; cd bb; for f in $(busybox wget -qO- $S/bb.list); do busybox wget -q $S/bb/$f; done; cd /root
if tr '\0' '\n' < /proc/device-tree/compatible | grep -qx apple,d331p; then
	export HWCFG=0x80000051
	# On the XS Max the sw_sdn hog alone leaves the link down: pulse it low
	python3 - <<'EOF'
import mmap, os, time
fd = os.open("/dev/mem", os.O_RDWR | os.O_SYNC)
gpio = memoryview(mmap.mmap(fd, 0x4000, offset=0x23c100000)).cast("I")
if gpio[7] != 0x72603:
    raise SystemExit(f"AP GPIO 7 is {gpio[7]:#x}, not 0x72603, leaving it")
gpio[7] = 0x72602
time.sleep(0.2)
gpio[7] = 0x72603
EOF
fi
# the link takes a few seconds to train after the pulse
for i in 1 2 3 4 5 6 7 8 9 10; do
	[ -e /sys/bus/pci/devices/0000:02:00.0 ] && break
	echo 1 > /sys/bus/pci/rescan
	sleep 1
done
[ -e /sys/bus/pci/devices/0000:02:00.0 ] || { echo "no modem on PCIe"; exit 1; }
insmod /root/iosm.ko auto_open=${AUTOOPEN:-1}; sleep 2
sh /root/bbload.sh
sleep 3
dmesg | grep -iE "iosm|wwan" | grep -v "iosm ler" | tail -20
ls /dev/wwan* 2>&1
cat /sys/kernel/debug/iosm_boot/stage
# keep reading the firmware's trace, or iosm's relay buffer fills and drops it
T=$(ls /sys/kernel/debug/wwan/*/iosm/trace0 2>/dev/null)
[ -n "$T" ] && (while [ -e $T ]; do cat $T >> /root/trace.bin; sleep 0.2; done &)
