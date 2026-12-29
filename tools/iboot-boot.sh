#!/bin/bash
# Boot through Apple's recovery chain, with m1n1 where the restore
# kernelcache goes. iBSS has DRAM, the ADT and the display up by then, and
# m1n1 gets real BootArgs.
#
# The order and component types come from HoolockLinux's remoteboot.sh. A12
# manifests are tied to the ECID, but any IM4M parses once
# tools/iboot-image4-patch.py stops iBoot checking its contents.
#
# The phone must be in pwned DFU (usbliter8). Sending anything while it's
# still in DFU breaks the exploit's handler, so each step checks the mode.
set -u
cd "$(dirname "$0")/.."

IBOOT=${IBOOT:-build/iboot}
IBSS=$IBOOT/iBSS.patched.raw
RDTR=$IBOOT/devicetree.img4
RTSC=$IBOOT/trustcache.img4
KRNL=${1:-$IBOOT/kernelcache.img4}

mode() { irecovery -q 2>/dev/null | sed -n 's/^MODE: //p'; }
pwnd() { irecovery -q 2>/dev/null | sed -n 's/^PWND: //p'; }

wait_mode() {
	local want=$1 n=${2:-20} i
	for ((i = 0; i < n; i++)); do
		[ "$(mode)" = "$want" ] && return 0
		sleep 1
	done
	return 1
}

send() {
	echo "  send $1"
	timeout 300 irecovery -f "$1" >/dev/null 2>&1 || {
		echo "  upload failed: $1"
		exit 1
	}
}

# iBoot logs a bad component and carries on, or falls over on one it can't
# use, so the mode afterwards is the only sign something went wrong.
cmd() {
	echo "  cmd $1"
	timeout 30 irecovery -c "$1" >/dev/null 2>&1
	sleep 1
	local m
	m=$(mode)
	if [ -z "$m" ] && [ "$1" != bootx ]; then
		echo "  device fell off USB on '$1'"
		exit 1
	fi
	echo "    mode: '${m:-gone}'"
}

for f in "$IBSS" "$RDTR" "$RTSC"; do
	[ -f "$f" ] || {
		echo "missing $f: run make images (with BOARD=n841 on an XR)"
		exit 1
	}
done
[ -f "$KRNL" ] || {
	echo "missing $KRNL: run make kernelcache, or make boot to build and send it"
	exit 1
}

if ! wait_mode DFU 5; then
	echo "not in DFU, mode is '$(mode)'. Put it back in DFU and run usbliter8."
	exit 1
fi
if [ -z "$(pwnd)" ]; then
	echo "in DFU but not pwned, usbliter8 has not run."
	exit 1
fi

echo "pwned DFU, booting $IBSS"
# about 95 s at full speed, as through germin8's passthrough
timeout 300 build/venv/bin/python tools/dfuboot.py "$IBSS" >/dev/null 2>&1

wait_mode Recovery 20 || {
	echo "iBSS did not come up, mode is '$(mode)'"
	exit 1
}
echo "iBSS up in recovery"

send "$RDTR"
cmd devicetree
send "$RTSC"
cmd firmware
# Optional coprocessor firmware, see "make ticket". Without it nothing changes.
for f in "$IBOOT"/gfx.img4 "$IBOOT"/sio.img4; do
	[ -f "$f" ] || continue
	send "$f"
	cmd firmware
done
send "$KRNL"
cmd bootx
