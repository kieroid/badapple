#!/bin/sh
# Runs on the phone from the plain ramdisk ("make boot"), with the repo
# served on the host:
#   python3 -m http.server 8003 --bind 172.16.42.2
#   tools/tsh.py "wget -qO- http://172.16.42.2:8003/tools/pmos/install.sh | NOW=$(date +%s) sh"
# Puts a fresh ext4 with rootfs.tar on nvme0n1p2 and boot.bin on p1. If p2 is
# missing it partitions the disk first: GPT, p1 512MB FAT32, p2 the rest.
set -e
set -o pipefail
# build.sh packs the XS Max's firmware and the boot.bin from build/iboot
tr '\0' '\n' < /proc/device-tree/compatible | grep -qx apple,d331p ||
	{ echo "Nura installs on the XS Max only for now"; exit 1; }
# The ramdisk clock starts in 1979, and m1n1 boots the newest .bin by date.
date -s "@${NOW:?run with NOW=\$(date +%s) from the host}" >/dev/null
H=http://172.16.42.2:8003/build/pmos
# the partition the chainload kernelcache looks for, from the Makefile
BOOT_PART=$(wget -q -O - ${H%/build/pmos}/Makefile | sed -n 's/^BOOT_PART := //p')
: "${BOOT_PART:?no BOOT_PART in the served Makefile}"
D=/tmp/dt
mkdir -p $D && wget -q -O - $H/disktools.tar | tar x -C $D
mkdir -p $D/dev $D/proc $D/sys
mount --bind /dev $D/dev && mount -t proc proc $D/proc && mount -t sysfs sys $D/sys
if [ ! -e /dev/nvme0n1p2 ]; then
	printf 'label: gpt\nsize=512MiB, type=uefi, name=boot\ntype=linux, name=pmos\n' |
		chroot $D sfdisk -q --wipe always /dev/nvme0n1
	sleep 2
	chroot $D mkfs.vfat -F 32 -n BOOT /dev/nvme0n1p1
fi
chroot $D sfdisk -q --part-uuid /dev/nvme0n1 1 $BOOT_PART
chroot $D mkfs.ext4 -q -F -L pmOS /dev/nvme0n1p2
mkdir -p /mnt/r && mount /dev/nvme0n1p2 /mnt/r
wget -q -O - $H/rootfs.tar | tar x -C /mnt/r
# iOS's factory data from harvest.sh, kept with the system that uses it
if [ -s /tmp/harvest/SHA256SUMS ]; then
	mkdir -p /mnt/r/var/lib/harvest
	cp /tmp/harvest/* /mnt/r/var/lib/harvest/
	chmod 700 /mnt/r/var/lib/harvest	# personal, root only
fi
umount /mnt/r
mkdir -p /mnt/b && mount /dev/nvme0n1p1 /mnt/b
wget -q -O /mnt/b/boot.tmp ${H%/pmos}/iboot/boot.bin
mv /mnt/b/boot.tmp /mnt/b/boot.bin
umount /mnt/b
sync
echo DONE
# the ramdisk's init switches to Nura when this shows up
touch /run/nura
