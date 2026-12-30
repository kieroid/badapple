#!/bin/sh
# SPDX-License-Identifier: GPL-2.0+ OR MIT
# Copyright (c) 2026 kiki <kieran@lavato.net>
#
# make doctor: check the host tools, the build state and the phone, and say
# what to run next. Changes nothing. Exits 1 when a required tool is missing.

fail=0
IBOOT=${IBOOT:-build/iboot}
ok()   { printf '  ok       %s\n' "$1"; }
miss() { printf '  missing  %s: %s\n' "$1" "$2"; }

tool() {	# tool NAME HINT [optional]
	if command -v "$1" >/dev/null 2>&1; then ok "$1"
	else miss "$1" "$2"; [ -n "$3" ] || fail=1; fi
}

file() {	# file PATH HINT
	if [ -e "$1" ]; then ok "$1"; else miss "$1" "$2"; fi
}

echo "host tools"
for t in clang ld.lld dtc cpp python3 git curl cpio gzip; do
	tool "$t" "install it"
done
tool rustc "install Rust with rust-src"
src="$(rustc --print sysroot 2>/dev/null)/lib/rustlib/src/rust/library"
if [ -d "$src" ]; then ok "rust-src"; else miss rust-src "install the Rust standard library sources"; fail=1; fi
tool ipsw "https://github.com/blacktop/ipsw"
tool irecovery "libirecovery"
tool idevicerestore "only for make ticket" optional
tool meson "only for make rootfs" optional
tool ninja "only for make rootfs" optional
tool llvm-config "only for make rootfs" optional
tool sudo "only for tools/pmos/build.sh" optional

echo "build"
file build/m1n1 "make deps"
file build/linux "make deps"
file build/hoolock-docs "make deps"
file build/venv "make deps"
file $IBOOT/iBSS.patched.raw "make images IPSW=... IPSW_FILE=..."
file $IBOOT/devicetree.img4 "make images IPSW=..."
file $IBOOT/bcmfw.cpio "make images IPSW_FILE=..."
file $IBOOT/mtfw.cpio "make images IPSW=..., or there is no touch"
file $IBOOT/aopfw.cpio "make images IPSW=..., or there are no sensors"
file $IBOOT/apticket.im4m "make ticket TICKET_IPSW=..., for GPU and audio"
file $IBOOT/gfx.img4 "make images, after make ticket"
file $IBOOT/sio.img4 "make images, after make ticket"
file build/alpine/rootfs/usr/bin/cl-test "make rootfs, for Nura"

echo "phone"
found=
for d in /sys/bus/usb/devices/*; do
	[ "$(cat "$d/idVendor" 2>/dev/null)" = 05ac ] || continue
	case "$(cat "$d/idProduct")" in
	1227) if grep -q 'PWND:\[' "$d/serial" 2>/dev/null; then
		ok "pwned DFU: make boot"
	      else
		miss "DFU" "not pwned yet, run usbliter8"
	      fi; found=1 ;;
	1281) ok "recovery mode, iBSS is running"; found=1 ;;
	4142) ok "Linux is running: tools/tsh.py \"cmd\""; found=1 ;;
	esac
done
[ -n "$found" ] || miss phone "not connected, or not in DFU"

exit $fail
