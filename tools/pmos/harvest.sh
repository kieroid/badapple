#!/bin/sh
# Runs on the phone from the plain ramdisk, before install.sh wipes iOS.
# flash.sh serves the repo and pulls the result from /tmp/harvest.
#
# iOS keeps the phone's factory calibration (FDR), the modem's NVM and its
# signed boot files outside the encrypted Data volume, so Linux can read them.
# Only an iOS restore gets them back, and the modem needs them.
set -e
S=http://172.16.42.2:8003
H=/tmp/harvest
M=/tmp/ios

# APFS containers have "NXSB" at byte 32
magic=$(dd if=/dev/nvme0n1p1 bs=1 skip=32 count=4 2>/dev/null)
[ "$magic" = NXSB ] || { echo "NONE: no iOS on the NVMe"; exit 0; }

grep -qw apfs /proc/modules ||
	{ wget -qO /tmp/apfs.ko $S/build/apfs/apfs.ko && insmod /tmp/apfs.ko; }
rm -rf $H && mkdir -p $H $M
# Volume numbers move between iOS versions, so go by what's inside.
for v in 0 1 2 3 4 5 6 7 8 9; do
	mount -t apfs -o ro,vol=$v /dev/nvme0n1p1 $M 2>/dev/null || continue
	if [ -d $M/FactoryData ]; then
		tar cf $H/hardware.tar -C $M .
	elif [ -d $M/bbfs ]; then
		tar cf $H/baseband-data.tar -C $M .
	elif [ -d $M/Cryptexes ]; then
		(cd $M && tar cf $H/preboot.tar */usr/local/standalone/firmware/Baseband \
			*/System/Library/Caches/apticket.der) ||
			{ umount $M; echo "FAILED: no modem files on Preboot"; exit 1; }
	fi
	umount $M
done
for f in hardware baseband-data preboot; do
	[ -s $H/$f.tar ] || { echo "FAILED: no $f volume found"; exit 1; }
done
tr -d '\0' < /proc/device-tree/serial-number > $H/serial
cd $H && sha256sum *.tar serial > SHA256SUMS
echo "SAVED: $(du -sh $H | cut -f1) in $H"
