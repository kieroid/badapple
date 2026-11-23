#!/bin/sh
# One shot after a fresh XR boot: fetch, load iosm, boot the modem. The host
# serves iosm.ko, these scripts, bb.list and the files it names under bb/.
S=http://172.16.42.2:8003
cd /root
for f in iosm.ko bbload.sh at.sh; do busybox wget -qO $f $S/$f; done
mkdir -p bb; cd bb; for f in $(busybox wget -qO- $S/bb.list); do [ -f $f ] || busybox wget -q $S/bb/$f; done; cd /root
echo 0 > /sys/bus/pci/devices/0000:02:00.0/link/l1_aspm
insmod /root/iosm.ko run_init=${RUNINIT:-1} rt_msgs=${RTMSGS:-1} auto_open=${AUTOOPEN:-1}; sleep 2
sh /root/bbload.sh
sleep 3
dmesg | grep -iE "iosm|wwan" | grep -v "iosm ler" | tail -20
ls /dev/wwan* 2>&1
cat /sys/kernel/debug/iosm_boot/stage
for d in /dev/wwan0at0 /dev/wwan0at1; do [ -e $d ] && { echo "== $d"; sh /root/at.sh $d AT ATI; }; done
dmesg | grep -E "dl p|auto open|msg\[" > /root/dl.log; wc -l /root/dl.log
for f in $(find /sys/kernel/debug/wwan -name "trace[0-9]*" 2>/dev/null); do cat $f >> /root/trace.bin; done; ls -la /root/trace.bin 2>&1
