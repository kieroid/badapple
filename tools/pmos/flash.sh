#!/bin/bash
# Install Nura in one go from the PC: boot the phone, save what iOS keeps that
# only a restore brings back, wipe it and install, then switch into Nura.
# The phone goes through DFU once. Run it with "make install".
set -eu
cd "$(dirname "$0")/../.."
S=http://172.16.42.2:8003
TSH=tools/tsh.py

[ -s build/pmos/rootfs.tar ] || { echo "no build/pmos/rootfs.tar, run tools/pmos/build.sh"; exit 1; }

if ! $TSH true 2>/dev/null; then
	echo "no shell on the phone, booting it (it must be in pwned DFU)"
	make boot
	for i in $(seq 60); do $TSH true 2>/dev/null && break; sleep 2; done
	$TSH true >/dev/null || { echo "the phone did not come up"; exit 1; }
fi

if ! curl -sf -o /dev/null $S/Makefile; then
	python3 -m http.server 8003 --bind 172.16.42.2 >/dev/null 2>&1 &
	trap 'kill $!' EXIT
	sleep 1
fi
$TSH "wget -qO- $S/Makefile >/dev/null" ||
	{ echo "the phone can't reach port 8003 here, check the firewall"; exit 1; }

echo "saving iOS's factory data"
$TSH "date -s @$(date +%s) >/dev/null"
out=$($TSH "wget -qO- $S/tools/pmos/harvest.sh | sh")
echo "$out"
case $out in
SAVED*)
	serial=$($TSH "cat /tmp/harvest/serial")
	H=build/harvest-$serial
	mkdir -p "$H"
	$TSH "(tar cf - -C /tmp/harvest . | nc -l -p 7000 &)"
	sleep 1
	tar xf - -C "$H" < /dev/tcp/172.16.42.1/7000
	(cd "$H" && sha256sum -c --quiet SHA256SUMS) ||
		{ echo "the copy in $H doesn't match the phone, stopping"; exit 1; }
	echo "saved to $H. Keep it: it's personal, and only an iOS restore makes it again."
	;;
NONE*) ;;
*) exit 1 ;;
esac

if $TSH "[ -e /dev/nvme0n1p2 ]"; then
	echo "Nura's partitions are there, this replaces the system on nvme0n1p2."
else
	echo "This wipes the whole NVMe, iOS included."
fi
read -rp "Install Nura? [y/N] " ok
[ "$ok" = y ] || exit 1
$TSH "wget -qO- $S/tools/pmos/install.sh | NOW=$(date +%s) sh"
echo "switching into Nura. Log in as user."
