#!/bin/sh
# Flashless boot of the XMM7560 over the iosm debugfs boot pipe, after
# libBBUpdaterDynamic (BBUICE18Programmer::program). Files in $D.
P=/sys/kernel/debug/${MOD:-iosm}_boot/pipe; S=/sys/kernel/debug/${MOD:-iosm}_boot/stage
D=${D:-/root/bb}
T=/tmp/bbl; mkdir -p $T

b() { printf "$(printf '\\%03o' "$@")"; }
le16() { b $(($1 & 255)) $(($1 >> 8 & 255)); }
le32() { b $(($1 & 255)) $(($1 >> 8 & 255)) $(($1 >> 16 & 255)) $(($1 >> 24 & 255)); }
# PSI enhanced command {u32 param, u16 cmd, u16 xor}
cmd() { le32 $2; le16 $1; le16 $(( ($1 ^ $2 ^ ($2 >> 16)) & 0xffff )); }
# one write() per call; payload up to 512K per write
send() { n=$(stat -c %s $1); dd if=$1 of=$P bs=524288 iflag=fullblock 2>/dev/null || { echo "write $1 ($n) failed"; exit 1; }; }
# one message per read(); retry on the driver's 3 s timeout
rd() {
	for i in 1 2 3 4 5 6 7 8 9 10; do
		dd if=$P of=$T/r bs=1048576 count=1 2>/dev/null && [ -s $T/r ] && break
	done
	[ -s $T/r ] || { echo "read failed"; exit 1; }
}
hex() { od -An -tx1 -v $T/r | tr -d ' \n'; }
u32() { od -An -tu4 -j $1 -N 4 $T/r | tr -d ' '; }
u16() { od -An -tu2 -j $1 -N 2 $T/r | tr -d ' '; }

if [ -n "$RESUME" ]; then
	{ le32 1; le32 0; } > $T/c; send $T/c; echo "resumed: empty header for $RESUME"
else
cat $S
echo "PSI $(stat -c %s $D/psi_ram.bin)"
send $D/psi_ram.bin
cat $S

rd; m=$(u16 0); printf "PSI mode 0x%x\n" $m
[ $m = 462 ] || { echo "not secure mode (0x1ce)"; exit 1; }

# MRC fastboot: cmd 0x20, param = data length, then the data
n=$(stat -c %s $D/mrc.dat)
{ cmd 32 $n; cat $D/mrc.dat; } > $T/mrc; send $T/mrc
rd; echo "MRC rsp $(hex | cut -c1-48) id $(u16 4) result $(u32 8)"
[ $(u32 8) = 0 ] && { tail -c +13 $T/r > /root/mrc.new; echo "new MRC data saved to /root/mrc.new"; }

# personalization info: cmd 0xee
cmd 238 0 > $T/c; send $T/c
rd; echo "pers $(stat -c %s $T/r) bytes, max root packet $(u32 4)"
cp $T/r /root/pers.bin
[ -f $D/bbticket.der ] || { echo "no bbticket.der, stopping"; exit 0; }

# root manifest: u16 length + bbticket.der
n=$(stat -c %s $D/bbticket.der)
{ le16 $n; cat $D/bbticket.der; } > $T/m; send $T/m
rd; echo "hash rsp $(stat -c %s $T/r) bytes magic $(printf %x $(u16 0)) count $(u32 4)"
cp $T/r /root/hash.bin
le16 3777 > $T/c; send $T/c	# 0x0ec1 mode end

# EBL: cmd 2, 0xaa00; length, 0xcccc; data; result byte [1] 0xa5
cmd 2 0 > $T/c; send $T/c
rd; echo "ebl cmd $(hex)"
le32 $(stat -c %s $D/ebl.bin) > $T/c; send $T/c
rd; echo "ebl len $(hex)"
send $D/ebl.bin
rd; echo "ebl data $(hex)"

# NVM files go out as {u32 1, u32 size} + data; a missing one is the bare
# header (BBUICENVMImage::generateBinHeader)
for f in static.nvm dynamic.nvm calib.nvm; do
	n=0; [ -f $D/$f ] && n=$(stat -c %s $D/$f)
	{ le32 1; le32 $n; [ -f $D/$f ] && cat $D/$f; } > $T/$f
done

# image download
rd; echo "start $(hex)"
[ $(u32 0) = 1 ] || { echo "no Start packet"; exit 1; }
# RSVD=0x52535452 ("RSTR") is the restore cookie iOS sends when the modem has no NVM yet
{ le32 2; le32 16; le32 $(( ${HWCFG:-0x80000054} )); le32 $(( ${RSVD:-0} )); le32 0; le32 0; } > $T/c; send $T/c
fi
while :; do
	rd; t=$(u32 0)
	case $t in
	3)
		off=$(u32 8); len=$(u32 12); nl=$(u32 16)
		name=$(dd if=$T/r bs=1 skip=20 count=$nl 2>/dev/null | tr -d '\000')
		echo "readfile $name $off $len"
		f="$D/$name"; [ -f "$T/$name" ] && f="$T/$name"
		# non-ELF items (NVM, bbcfg.bin) carry {u32 1, u32 size}
		case $name in *.elf) ;; *) if [ -f "$D/$name" ] && [ ! -f "$T/$name" ]; then
			{ le32 1; le32 $(stat -c %s "$D/$name"); cat "$D/$name"; } > "$T/$name"; f="$T/$name"; fi ;; esac
		if [ ! -f "$f" ]; then
			# missing file: empty NVM-style image (bare header)
			[ $off = 0 ] && [ $len = 8 ] || { echo "unknown file $name"; exit 1; }
			echo "  missing, sending empty header"
			{ le32 1; le32 0; } > $T/$name; f=$T/$name
		fi
		dd if="$f" of=$P bs=524288 skip=$off count=$len iflag=skip_bytes,count_bytes,fullblock 2>/dev/null || { echo "readfile write failed"; exit 1; }
		;;
	4)
		printf "done status 0x%x\n" $(u32 8)
		echo 'module iosm +p' > /sys/kernel/debug/dynamic_debug/control
		{ le32 5; le32 0; } > $T/c; send $T/c
		break
		;;
	*)
		echo "packet $t: $(hex | cut -c1-96)"; exit 1
		;;
	esac
done
# watch the exec stage: full state every 10 ms, scratchpad dumps at RUN and after
M=$(dirname $S)/mmio; last=; n=0; run=
while [ $n -lt 300 ]; do
	v="$(cat $S 2>/dev/null)"
	[ "$v" != "$last" ] && echo "$(cut -d" " -f1 /proc/uptime) $v" && last=$v
	case "$v" in *600df00d*) [ -z "$run" ] && { run=$n; cat $M > /root/mmio_run.txt; } ;; esac
	[ -n "$run" ] && [ $n = $((run + 15)) ] && cat $M > /root/mmio_run150.txt
	n=$((n + 1)); sleep 0.01
done
