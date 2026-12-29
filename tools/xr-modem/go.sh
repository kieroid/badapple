#!/bin/sh
# One shot after a fresh XR boot: fetch, load iosm, boot the modem. The host
# serves build/modem: iosm.ko, bbload.sh, bb.list and bb/, see docs/modem.md.
S=http://172.16.42.2:8003
cd /root
for f in iosm.ko bbload.sh; do busybox wget -qO $f $S/$f; done
mkdir -p bb; cd bb; for f in $(busybox wget -qO- $S/bb.list); do [ -f $f ] || busybox wget -q $S/bb/$f; done; cd /root
echo 0 > /sys/bus/pci/devices/0000:02:00.0/link/l1_aspm
insmod /root/iosm.ko auto_open=${AUTOOPEN:-1}; sleep 2
sh /root/bbload.sh
sleep 3
dmesg | grep -iE "iosm|wwan" | grep -v "iosm ler" | tail -20
ls /dev/wwan* 2>&1
cat /sys/kernel/debug/iosm_boot/stage
