#!/bin/sh
# Fill build/modem for go.sh from a harvest that make install saved:
#   tools/xr-modem/bundle.sh build/harvest-<serial>
# Needs iosm.ko built for the running kernel, see docs/modem.md.
set -eu
cd "$(dirname "$0")/../.."
H=${1:?usage: $0 build/harvest-<serial>}
O=build/modem
K=build/linux/drivers/net/wwan/iosm/iosm.ko
[ -f $K ] || { echo "no $K, build the kernel modules first"; exit 1; }
# only what this makes: build/modem also holds captures nothing else has
rm -rf $O/bb $O/x && mkdir -p $O/bb $O/x
tar xf $H/preboot.tar -C $O/x
tar xf $H/baseband-data.tar -C $O/x ./bbfs
tar xf $H/hardware.tar -C $O/x ./FactoryData
cp $O/x/*/usr/local/standalone/firmware/Baseband/ICE18/* $O/bb/
cp $O/x/bbfs/static.nvm $O/x/bbfs/dynamic.nvm $O/x/bbfs/mrc.dat $O/bb/
F=$O/x/FactoryData/System/Library/Caches/com.apple.factorydata
cp $F/bbcl-* $O/bb/calib.nvm
cp $F/bbpv-* $O/bb/prov.der
rm -rf $O/x
ls $O/bb > $O/bb.list
cp $K tools/xr-modem/go.sh tools/xr-modem/bbload.sh tools/xr-modem/atari.py \
	tools/xr-modem/replay.py tools/xr-modem/nvmsync.py $O/
echo "$O ready: $(wc -l < $O/bb.list) files"
