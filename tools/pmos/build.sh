#!/bin/bash
# build.sh: build build/pmos/rootfs.tar for nvme0n1p2: Nura with
# Plasma Mobile from pmbootstrap, our Mesa from "make rootfs", the phone
# firmware from the ramdisk cpios, and tools/pmos/overlay. Also disktools.tar,
# the mkfs tools install.sh runs from the ramdisk. Needs sudo to read the
# root-owned chroot.
set -e
: "${PMOS_PASSWORD:?set PMOS_PASSWORD, the password for the phone user}"
# our Rusticl links clang and the SPIR-V translator; the loader finds it.
# A terminal, a file manager and a browser for WebGL, not the full app set;
# PulseAudio, which the overlay configures; busybox-extras for telnetd.
INSTALL_ARGS="--no-recommends --add qmlkonsole,dolphin,firefox-esr,mobile-config-firefox,spectacle,postmarketos-base-ui-audio-backend-pulseaudio,busybox-extras,clang22-libs,spirv-llvm-translator-libs,opencl-icd-loader"
cd "$(dirname "$0")/../.."
P=build/pmos
C=$P/work/chroot_rootfs_qemu-aarch64
R=build/alpine/rootfs
O=$P/overlay
U=https://dl-cdn.alpinelinux.org/alpine/v3.24
CHANNEL=v26.06
PMB_VER=3.13.1

mkdir -p $P
# pinned rather than the host's, which may not know this channel
# one folder per version, so bumping PMB_VER fetches the new one
PMB=$P/pmbootstrap-$PMB_VER
[ -d $PMB ] || git clone -q --depth 1 -b $PMB_VER https://gitlab.nura.eco/nura/pmbootstrap.git $PMB
pmbootstrap() { python3 $PWD/$PMB/pmbootstrap.py "$@"; }
[ -d $P/pmaports ] || {
	git clone -q --depth 1 -b $CHANNEL https://gitlab.nura.eco/nura/pmaports.git $P/pmaports
	# pmbootstrap wants origin/main to exist
	git -C $P/pmaports fetch -q --depth 1 origin main:refs/remotes/origin/main
}
# qemu-aarch64 stands in for a device package; our kernel boots it
[ -f $P/pmbootstrap.cfg ] || cat > $P/pmbootstrap.cfg <<CFG
[pmbootstrap]
aports = $PWD/$P/pmaports
device = qemu-aarch64
extra_packages = e2fsprogs,openssh-server
hostname = xsmax
is_default_channel = False
jobs = $(nproc)
kernel = lts
service_manager = systemd
ui = plasma-mobile
work = $PWD/$P/work
CFG
[ -d $P/work ] || yes "" | pmbootstrap -c $P/pmbootstrap.cfg init >/dev/null
pmbootstrap -c $P/pmbootstrap.cfg -y install --no-image --password "$PMOS_PASSWORD" $INSTALL_ARGS
pmbootstrap -c $P/pmbootstrap.cfg shutdown

rm -rf $O
mkdir -p $O/usr/lib $O/usr/share $O/etc/OpenCL $O/etc/apk/keys
cp -a tools/pmos/overlay/. $O/
cp -a $R/usr/lib/dri $R/usr/lib/gbm $R/usr/lib/libgallium-*.so $R/usr/lib/libvulkan_asahi.so \
    $R/usr/lib/lib{EGL,gbm,GL,GLESv1_CM,GLESv2,RusticlOpenCL}.so* $O/usr/lib/
cp -a $R/usr/share/vulkan $R/usr/share/drirc.d $O/usr/share/
cp -a $R/etc/OpenCL/vendors $O/etc/OpenCL/
mkdir -p $O/usr/bin && cp $R/usr/bin/cl-test $O/usr/bin/
# pmbootstrap leaves etc/apk/keys empty, and apk then refuses every package
# (two copies: some keys are in both directories)
cp $C/usr/share/apk/keys/*.pub $O/etc/apk/keys/
cp $C/usr/share/apk/keys/aarch64/*.pub $O/etc/apk/keys/
# into usr/, since /lib is a link to it
for c in build/iboot/mtfw.cpio build/iboot/bcmfw.cpio; do (cd $O/usr && cpio -idm --quiet) < $c; done
# zram is built in, but without these modprobe fails and zram swap never starts
K=$(cat build/linux/include/config/kernel.release)
mkdir -p $O/usr/lib/modules/$K
cp build/linux/modules.builtin build/linux/modules.builtin.modinfo $O/usr/lib/modules/$K/
touch $O/usr/lib/modules/$K/modules.order
depmod -b $O/usr $K

# pmOS's own libgallium stays out, or apps that load it first crash ours
sudo tar --numeric-owner --format=gnu --exclude='./usr/lib/libgallium-*' -C $C -cf $P/rootfs.tar .
sudo chown "$(id -u):$(id -g)" $P/rootfs.tar
tar --numeric-owner --owner=0 --group=0 --format=gnu -C $O -rf $P/rootfs.tar .
# files for pmbootstrap's user, which exists before the overlay goes in
tar --numeric-owner --owner=10000 --group=10000 --format=gnu -C tools/pmos/home -rf $P/rootfs.tar home/user/.config

rm -rf $P/disktools
build/alpine/sbin/apk.static --arch aarch64 --usermode --keys-dir $PWD/$C/usr/share/apk/keys/aarch64 --no-scripts \
    -X $U/main -X $U/community --root $PWD/$P/disktools --initdb --update-cache \
    add busybox sfdisk e2fsprogs dosfstools >/dev/null
tar -C $P/disktools -cf $P/disktools.tar .
