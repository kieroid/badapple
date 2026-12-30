# SPDX-License-Identifier: GPL-2.0+ OR MIT
# Copyright (c) 2026 kiki <kieran@lavato.net>
# doctor       check tools, build state and the phone; says what to run next
# check        compile the device tree alone, no kernel tree needed
# deps         clone m1n1, the kernel and Hoolock's docs into build/, patch them
# patch        apply patches/ again; safe to re-run
# pmgr         regenerate dts/t8020-pmgr.dtsi, needs DT=<DeviceTree im4p>
# m1n1, kernel, initramfs  build or fetch one part
# ticket       fetch an Apple ticket for coprocessor firmware (phone in DFU,
#              TICKET_IPSW=<signed .ipsw>)
# images       one time: patch iBSS, wrap the device tree, extract firmware
#              (IPSW=<unpacked ipsw dir>, IPSW_FILE=<.ipsw>)
# kernelcache  m1n1, DT, kernel and initramfs as a fake restore kernelcache
# m1n1cache    m1n1 alone, for its proxy
# bootbin      boot.bin for the NVMe, and the m1n1 that loads it
# boot         build the kernelcache and send it to a phone in pwned DFU
# rootfs       cross-build Mesa and tools/cl-test.c into build/alpine/rootfs
# apfs         read-only APFS module, for saving iOS's factory data
# install      boot the phone, save its iOS factory data, install Nura

# d331p is the XS Max, n841 the XR.
BOARD ?= d331p
DTS := dts/t8020-$(BOARD).dts
DTB := build/t8020-$(BOARD).dtb
PP  := build/t8020-$(BOARD).dts.pp

CPPFLAGS := -nostdinc -Iinclude -Idts -undef -D__DTS__ -x assembler-with-cpp

KDIR      ?= build/linux
M1N1_SRC  ?= build/m1n1
CONFIG_16K := build/hoolock-docs/config_16k

# bootx wants a Mach-O, so this is the one m1n1 build that can be packed as a
# kernelcache. m1n1.bin is raw and gets rejected without a word.
M1N1      := $(M1N1_SRC)/build/m1n1-idevice.macho
IMAGE     := $(KDIR)/arch/arm64/boot/Image.gz
INITRAMFS := build/initramfs.gz

KBUILD := LLVM=1 ARCH=arm64

# Per phone, since the images in it are: build/iboot-n841 for the XR.
IBOOT       := build/iboot$(if $(filter-out d331p,$(BOARD)),-$(BOARD))
MACHO       := $(IBOOT)/m1n1-linux.macho
KERNELCACHE := $(IBOOT)/kernelcache.img4
MONITOR     := $(M1N1_SRC)/build/monitor-stub.macho

# Any manifest does once iBSS is patched. A12 ones are tied to an ECID.
IM4M := build/hoolock-docs/binaries/im4m/0x8015.im4m

# For "make images". File names carry build numbers, so match on the stem.
IPSW     ?=
IBSS_IM4P = $(firstword $(wildcard $(IPSW)/Firmware/dfu/iBSS.$(BOARD)*.im4p))
ADT_IM4P  = $(firstword $(wildcard $(IPSW)/Firmware/all_flash/DeviceTree.$(BOARD)ap*.im4p))
# One IPSW can carry several boards' touch firmware: D331p_, N841_ and so on.
MTFW_IM4P = $(if $(IPSW),$(firstword $(shell find $(IPSW)/Firmware -maxdepth 1 -iname '$(BOARD)_Multitouch.im4p')))
GFX_IM4P  = $(firstword $(wildcard $(IPSW)/Firmware/agx/armfw_g11p.im4p))
SIO_IM4P  = $(firstword $(wildcard $(IPSW)/Firmware/SmartIOFirmware*.im4p $(IPSW)/Firmware/*/SmartIOFirmware*.im4p))
AOP_IM4P  = $(firstword $(wildcard $(IPSW)/Firmware/AOP/aopfw-iphone11aop.im4p))
# The .ipsw itself: wifi and Bluetooth firmware are in its root filesystem.
IPSW_FILE ?=

# tty0 is m1n1's framebuffer, earlycon the UART. The shell is on USB.
BOOTARGS ?= earlycon console=tty0 ignore_loglevel cma=64M

# $(call need,VALUE,what to set): stop with a hint when VALUE is empty
need = @test -n "$(1)" || { echo "set $(2)"; exit 1; }

.PHONY: doctor check deps patch pmgr m1n1 kernel initramfs images ticket kernelcache \
	m1n1cache bootbin boot rootfs apfs install clean FORCE
FORCE:

doctor:
	@IBOOT=$(IBOOT) ./tools/doctor.sh

check: $(DTB)

$(DTB): $(DTS) dts/t8020.dtsi dts/t8020-pmgr.dtsi
	mkdir -p build
	cpp $(CPPFLAGS) $< -o $(PP)
	dtc -I dts -O dtb -o $@ $(PP)
	@echo "built $@"

# The commits patches/ was made on. Bump them together with the patches.
M1N1_REV  := 4d21bc190c9221bbf0985b8e0826634c7427d0d6
LINUX_REV := 5655bf06d620ca87dbd1b1e98fb1f19bc7cf15f7
DOCS_REV  := 23ebe1fbc375599221553a7e1815e5de182a6b42

# $(call fetch,DIR,URL,REV): one commit, no history. Keyed on the checked out
# commit, so a bumped REV or a fetch that died halfway is fetched again.
fetch = test "$$(git -C $(1) rev-parse -q --verify HEAD 2>/dev/null)" = $(3) || \
	{ git init -q $(1) && git -C $(1) fetch -q --depth 1 $(2) $(3) && \
	git -C $(1) checkout -q FETCH_HEAD; }
HOOLOCK := https://github.com/HoolockLinux

deps:
	mkdir -p build
	$(call fetch,$(M1N1_SRC),$(HOOLOCK)/m1n1.git,$(M1N1_REV))
	$(call fetch,$(KDIR),$(HOOLOCK)/linux.git,$(LINUX_REV))
	$(call fetch,build/hoolock-docs,$(HOOLOCK)/docs.git,$(DOCS_REV))
	test -d build/venv || python3 -m venv --system-site-packages build/venv
	build/venv/bin/pip install -q construct pyusb
	$(MAKE) patch

# An applied patch reverses cleanly and is skipped. A conflict stops the build.
PATCHES ?= $(CURDIR)/patches/m1n1/*.patch $(CURDIR)/patches/linux/*.patch \
	   $(CURDIR)/patches/mesa/*.patch
patch:
	@set -e; \
	for p in $(PATCHES); do \
	    case $$p in \
	    */patches/linux/*) d=$(KDIR);; \
	    */patches/mesa/*) d=$(MESA_SRC); test -d $$d || continue;; \
	    *) d=$(M1N1_SRC);; \
	    esac; \
	    if git -C $$d apply --reverse --check $$p 2>/dev/null; then \
	        echo "  already applied: $$(basename $$p)"; \
	    else \
	        echo "  applying: $$(basename $$p)"; \
	        git -C $$d apply $$p; \
	    fi; \
	done

pmgr:
	./tools/gen-pmgr.sh $(DT)

m1n1: $(M1N1)

# USE_CLANG: no aarch64 gcc needed. BUILDSTD: Rust core from rust-src, no rustup.
$(M1N1): FORCE
	$(MAKE) -C $(M1N1_SRC) RELEASE=1 CHAINLOADING=1 USE_CLANG=1 BUILDSTD=1

kernel: $(IMAGE)

# tools/kernel.config goes over Hoolock's config on every build, so it sticks.
# KCONFIG_EXTRA takes scripts/config arguments for one-off builds, e.g.
# KCONFIG_EXTRA="--enable CONFIG_SOFTLOCKUP_DETECTOR". FORCE: make cannot see
# the kernel sources, kbuild keeps it incremental.
$(IMAGE): tools/kernel.config FORCE
	cp $(CONFIG_16K) $(KDIR)/.config
	cd $(KDIR) && ./scripts/kconfig/merge_config.sh -m -O . .config $(abspath tools/kernel.config) >/dev/null
	$(if $(KCONFIG_EXTRA),cd $(KDIR) && ./scripts/config $(KCONFIG_EXTRA))
	$(MAKE) -C $(KDIR) $(KBUILD) olddefconfig
	@! grep -E '^(CONFIG_|\# CONFIG_.* is not set)' tools/kernel.config | grep -vxFf $(KDIR)/.config || \
	    { echo "options above are missing from the kernel"; exit 1; }
	$(MAKE) -C $(KDIR) $(KBUILD) -j$$(nproc) Image.gz

# Read-only APFS for install.sh, which saves iOS's factory data before the
# wipe. Out of tree, rebuilt when the kernel release changes, not on every
# kernel build (that one touches generated headers and rebuilds the kernel).
APFS_SRC := build/apfs
APFS_REV := 84d02be3d0d9cbbd38cbd1b71866dd275c1427a4
apfs: $(APFS_SRC)/apfs.ko
$(APFS_SRC)/apfs.ko: $(KDIR)/include/config/kernel.release | $(IMAGE)
	$(call fetch,$(APFS_SRC),https://github.com/linux-apfs/linux-apfs-rw.git,$(APFS_REV))
	cd $(APFS_SRC) && ./genver.sh
	$(MAKE) -C $(KDIR) $(KBUILD) M=$(abspath $(APFS_SRC)) modules

initramfs: $(INITRAMFS)

# From make ticket. Set before images, which reads it when the Makefile loads.
TICKET := $(IBOOT)/apticket.im4m

# One time. The trustcache is a 24-byte header with no entries.
images: $(IBOOT)/iBSS.patched.raw $(IBOOT)/devicetree.img4 $(IBOOT)/trustcache.img4 \
	$(IBOOT)/bcmfw.cpio $(IBOOT)/aopfw.cpio \
	$(if $(MTFW_IM4P),$(IBOOT)/mtfw.cpio) \
	$(if $(wildcard $(TICKET)),$(IBOOT)/gfx.img4 $(IBOOT)/sio.img4)

$(IBOOT):
	mkdir -p $@

$(IBOOT)/iBSS.raw: | $(IBOOT)
	$(call need,$(IBSS_IM4P),IPSW=<unpacked ipsw dir>)
	ipsw img4 im4p extract -o $@ $(IBSS_IM4P)

$(IBOOT)/DeviceTree.bin: | $(IBOOT)
	$(call need,$(ADT_IM4P),IPSW=<unpacked ipsw dir>)
	ipsw img4 im4p extract -o $@ $(ADT_IM4P)

$(IBOOT)/iBSS.patched.raw: $(IBOOT)/iBSS.raw tools/iboot-image4-patch.py
	python3 tools/iboot-image4-patch.py $< $@

# The touch controller's firmware, as the op list apple-mt-spi replays, in a
# cpio that gets added to the initramfs. Apple's, so it never leaves build/.
$(IBOOT)/mtfw.cpio: tools/mtfw.py | $(IBOOT)
	$(call need,$(MTFW_IM4P),IPSW=<unpacked ipsw dir>)
	ipsw img4 im4p extract -o $(IBOOT)/mtfw.plist $(MTFW_IM4P)
	rm -rf $(IBOOT)/mtfw-root
	mkdir -p $(IBOOT)/mtfw-root/lib/firmware/apple
	python3 tools/mtfw.py $(IBOOT)/mtfw.plist \
	    $(IBOOT)/mtfw-root/lib/firmware/apple/$(BOARD)-mtfw.bin
	cd $(IBOOT)/mtfw-root && find . | cpio -o -H newc > ../mtfw.cpio

# The AOP's firmware for aop-t8020, which loads it itself.
$(IBOOT)/aopfw.cpio: | $(IBOOT)
	$(call need,$(AOP_IM4P),IPSW=<unpacked ipsw dir>)
	rm -rf $(IBOOT)/aopfw-root
	mkdir -p $(IBOOT)/aopfw-root/lib/firmware/apple
	ipsw img4 im4p extract -o $(IBOOT)/aopfw-root/lib/firmware/apple/aop-iphone11.bin $(AOP_IM4P)
	cd $(IBOOT)/aopfw-root && find . | cpio -o -H newc > ../aopfw.cpio

# The BCM4377's wifi and Bluetooth firmware, renamed for brcmfmac and
# hci_bcm4377. Apple's too, so it stays in build/ as well.
$(IBOOT)/bcmfw.cpio: tools/bcmfw.py | $(IBOOT)
	$(call need,$(IPSW_FILE),IPSW_FILE=<.ipsw file>)
	rm -rf $(IBOOT)/ios-root $(IBOOT)/bcmfw-root
	ipsw extract --files --pattern '.*(C-4377__s-B2/|bluetooth/BCM4377B2|C-4357__s-B1/|usr/sbin/BlueTool$$).*' \
	    -o $(IBOOT)/ios-root $(IPSW_FILE)
	python3 tools/bcmfw.py $(IBOOT)/ios-root/*/root $(IBOOT)/bcmfw-root $(BOARD)
	cd $(IBOOT)/bcmfw-root && find . | cpio -o -H newc > ../bcmfw.cpio

# Optional, for GPU and audio. iBoot only loads coprocessor firmware when the
# manifest lists it, and the borrowed ones don't, so ask Apple's TSS for a ticket
# for this phone once, in DFU. TICKET_IPSW is any .ipsw Apple still signs, and
# the ticket keeps working after that. TSS refuses ipsw's request but takes
# idevicerestore's. -t saves the ticket and exits.
ticket: | $(IBOOT)
	$(call need,$(TICKET_IPSW),TICKET_IPSW=<a signed .ipsw>)
	rm -rf $(IBOOT)/tss
	idevicerestore -t -C $(IBOOT)/tss $(TICKET_IPSW)
	python3 -c 'import gzip, plistlib, sys; \
	    sys.stdout.buffer.write(plistlib.loads(gzip.decompress(open(sys.argv[1], "rb").read()))["ApImg4Ticket"])' \
	    $(IBOOT)/tss/shsh/*.shsh > $(TICKET)

# The GPU coprocessor's firmware, sent with the firmware command.
$(IBOOT)/gfx.img4: $(TICKET) | $(IBOOT)
	$(call need,$(GFX_IM4P),IPSW=<unpacked ipsw dir>)
	ipsw img4 create --im4p $(GFX_IM4P) --im4m $(TICKET) --output $@

# The SIO DMA coprocessor's firmware, which audio needs. Same as the GPU's.
$(IBOOT)/sio.img4: $(TICKET) | $(IBOOT)
	$(call need,$(SIO_IM4P),IPSW=<unpacked ipsw dir>)
	ipsw img4 create --im4p $(SIO_IM4P) --im4m $(TICKET) --output $@

$(IBOOT)/empty_trustcache.bin: | $(IBOOT)
	printf '\001\000\000\000\156\027\150\027\210\055\104\100\203\266\363\042\006\274\117\027\000\000\000\000' > $@

$(IBOOT)/devicetree.img4: $(IBOOT)/DeviceTree.bin
	ipsw img4 create --input $< --type rdtr --im4m $(IM4M) --output $@

$(IBOOT)/trustcache.img4: $(IBOOT)/empty_trustcache.bin
	ipsw img4 create --input $< --type rtsc --im4m $(IM4M) --output $@

kernelcache: $(KERNELCACHE)

# m1n1 on its own, no Linux, for poking registers over its proxy.
m1n1cache: $(IBOOT)/kernelcache-m1n1.img4

$(IBOOT)/kernelcache-m1n1.img4: $(M1N1) FORCE | $(IBOOT)
	ipsw img4 create --input $(M1N1) --type rkrn --compress lzss \
	    --extra $(MONITOR) --im4m $(IM4M) --output $@

# m1n1 keeps only the last initramfs, so the phone's firmware cpios go on the
# end of ours, in one gzip. The kernelcache rules use FORCE so a BOOTARGS
# change on the command line is not ignored.
FW_CPIOS = $(wildcard $(IBOOT)/mtfw.cpio $(IBOOT)/bcmfw.cpio $(IBOOT)/aopfw.cpio)
BOOT_INITRAMFS = $(IBOOT)/initramfs-fw.gz

$(IBOOT)/initramfs-fw.gz: $(INITRAMFS) $(FW_CPIOS) | $(IBOOT)
	{ gzip -dc $(INITRAMFS); cat $(FW_CPIOS) /dev/null; } | gzip -9 > $@

# $(call payload,M1N1 BUILD,BOOTARGS): m1n1, bootargs, DT, kernel, initramfs
payload = { cat $(1); echo 'chosen.bootargs=$(2)'; cat $(DTB) $(IMAGE) $(BOOT_INITRAMFS); }

$(KERNELCACHE): $(M1N1) $(DTB) $(IMAGE) $(BOOT_INITRAMFS) FORCE | $(IBOOT)
	$(call payload,$(M1N1),$(BOOTARGS)) > $(MACHO)
	ipsw img4 create --input $(MACHO) --type rkrn --compress lzss \
	    --extra $(MONITOR) --im4m $(IM4M) --output $@
	@echo "built $@ ($$(stat -c%s $@) bytes)"

# kernelcache-chainload.img4 is m1n1 alone, small enough for the jig. It boots
# the newest .bin on the FAT partition install.sh makes with this PARTUUID.
BOOT_PART := 65f10032-02c6-4a7b-8623-373969fc66c4
bootbin: $(IBOOT)/boot.bin $(IBOOT)/kernelcache-chainload.img4

# hl_rd=nvme: the initramfs switches to Nura on nvme0n1p2. badapple.telnet
# starts the root shell tools/tsh.py uses; NURA_ARGS= leaves it off.
NURA_ARGS ?= badapple.telnet
$(IBOOT)/boot.bin: $(M1N1) $(DTB) $(IMAGE) $(BOOT_INITRAMFS) FORCE | $(IBOOT)
	$(call payload,$(M1N1_SRC)/build/m1n1.bin,$(BOOTARGS) hl_rd=nvme $(NURA_ARGS)) > $@

$(IBOOT)/kernelcache-chainload.img4: $(M1N1) FORCE | $(IBOOT)
	{ cat $(M1N1); echo 'chainload=$(BOOT_PART);*'; } > $(IBOOT)/chainload.macho
	ipsw img4 create --input $(IBOOT)/chainload.macho --type rkrn --compress lzss \
	    --extra $(MONITOR) --im4m $(IM4M) --output $@

# iboot-boot.sh checks for the one-time images itself.
boot: $(KERNELCACHE)
	IBOOT=$(IBOOT) ./tools/iboot-boot.sh $(KERNELCACHE)

# Needs tools/pmos/build.sh run first. Boots the phone itself if no shell is up.
install: bootbin apfs
	tools/pmos/flash.sh

# Mesa's build-time compilers for the host, pinned to the commit
# patches/mesa/*.patch was made on. Needs clang, LLVM's SPIR-V translator and
# libclc, and LLVM_DIR points at them.
MESA_SRC ?= build/mesa
MESA_REV := 34cfe73afd5c981b9531d27b9d7cb5333b7e03f5
LLVM_DIR ?= $(shell llvm-config --prefix)
MESA_BIN := $(MESA_SRC)/build/src

$(MESA_SRC)/build/build.ninja: $(wildcard patches/mesa/*.patch)
	$(call fetch,$(MESA_SRC),https://gitlab.freedesktop.org/mesa/mesa.git,$(MESA_REV))
	$(MAKE) patch PATCHES='$(wildcard $(CURDIR)/patches/mesa/*.patch)'
	test -f $(MESA_SRC)/build/build.ninja || PATH=$(LLVM_DIR)/bin:$$PATH \
	    PKG_CONFIG_PATH=$(LLVM_DIR)/lib64/pkgconfig meson setup $(MESA_SRC)/build $(MESA_SRC) \
	    -Dgallium-drivers= -Dvulkan-drivers= -Dplatforms= -Dglx=disabled -Degl=disabled \
	    -Dgbm=disabled -Dopengl=false -Dgles1=disabled -Dgles2=disabled -Dtools=asahi \
	    -Dmesa-clc=enabled -Dprecomp-compiler=enabled -Dllvm=enabled -Dbuildtype=debugoptimized

# Rusticl for the phone. apk.static builds an Alpine aarch64 sysroot without
# root to build against, and Mesa installs into build/alpine/rootfs. Mesa's
# build-time compilers come from the host build above.
ALPINE     := build/alpine
ALPINE_URL := https://dl-cdn.alpinelinux.org/alpine/v3.24
APK = $(ALPINE)/sbin/apk.static --arch aarch64 --usermode --no-scripts \
	--keys-dir $(abspath $(ALPINE))/usr/share/apk/keys/aarch64 \
	-X $(ALPINE_URL)/main -X $(ALPINE_URL)/community
SYSROOT_PKGS := musl-dev gcc g++ libdrm-dev llvm22-dev clang22-dev clang22-libclang \
	spirv-llvm-translator-dev spirv-tools-dev libclc-dev expat-dev zlib-dev zstd-dev \
	elfutils-dev opencl-headers opencl-icd-loader-dev wayland-dev wayland-protocols \
	libx11-dev libxext-dev libxfixes-dev libxshmfence-dev libxxf86vm-dev libxrandr-dev libxcb-dev xorgproto
RUST_DIR  := build/rust
RUST_VER  := 1.100.1
RUSTC     := $(RUST_DIR)/rustup/toolchains/$(RUST_VER)-x86_64-unknown-linux-gnu/bin/rustc
MESA_A12  := $(MESA_SRC)/build-a12
# Meson wants the build machine's wayland-scanner at the target's version
WL_VER    := 1.25.0
WL_DIR    := build/wayland-scanner
WL_SCANNER := $(WL_DIR)/bin/wayland-scanner
A12_CC    := clang --target=aarch64-alpine-linux-musl --sysroot=$(ALPINE)/root -fuse-ld=lld
HOST_PATH := PKG_CONFIG_PATH=$(abspath $(WL_DIR))/lib/pkgconfig:$(LLVM_DIR)/lib64/pkgconfig PATH=$(abspath $(WL_DIR))/bin:$(abspath $(dir $(RUSTC))):$(abspath $(MESA_BIN))/compiler/clc:$(abspath $(MESA_BIN))/asahi/clc:$(abspath $(MESA_BIN))/compiler/spirv:$(LLVM_DIR)/bin:$$PATH

rootfs: $(ALPINE)/rootfs/usr/bin/cl-test

# apk.static, and the keys it checks the packages with
alpine_get = mkdir -p $(ALPINE) && curl -fsS $(ALPINE_URL)/main/x86_64/ | \
	grep -o '$(1)-[0-9][^"]*\.apk' | head -1 | \
	xargs -I{} curl -fsS -o $(ALPINE)/$(1).apk $(ALPINE_URL)/main/x86_64/{} && \
	tar xzf $(ALPINE)/$(1).apk -C $(ALPINE) $(2) 2>/dev/null

$(ALPINE)/sbin/apk.static:
	$(call alpine_get,apk-tools-static,sbin/apk.static)

$(ALPINE)/usr/share/apk/keys:
	$(call alpine_get,alpine-keys,usr/share/apk/keys)

$(ALPINE)/root: | $(ALPINE)/sbin/apk.static $(ALPINE)/usr/share/apk/keys
	$(APK) --root $(abspath $@) --initdb --update-cache add $(SYSROOT_PKGS)

# The ramdisk: busybox, telnetd, a DHCP server for the host, a few tools and
# tools/initramfs/init. Built without root, so cpio sets the owners.
RD      := build/rd
RD_PKGS := busybox busybox-extras unudhcpd evtest libgpiod lm-sensors

$(RD)/bin/busybox: | $(ALPINE)/sbin/apk.static $(ALPINE)/usr/share/apk/keys
	rm -rf $(RD)
	$(APK) --root $(abspath $(RD)) --initdb --update-cache add $(RD_PKGS)
	rm -rf $(RD)/var/cache $(RD)/lib/apk $(RD)/etc/apk

$(INITRAMFS): $(RD)/bin/busybox tools/initramfs/init
	install -m755 tools/initramfs/init $(RD)/init
	cd $(RD) && find . | cpio -o -H newc -R 0:0 --quiet | gzip -9 > $(abspath $@)

$(RUSTC):
	mkdir -p $(RUST_DIR)
	curl -fsS -o $(RUST_DIR)/rustup-init \
	    https://static.rust-lang.org/rustup/dist/x86_64-unknown-linux-gnu/rustup-init
	chmod +x $(RUST_DIR)/rustup-init
	RUSTUP_HOME=$(abspath $(RUST_DIR))/rustup CARGO_HOME=$(abspath $(RUST_DIR))/cargo \
	    $(RUST_DIR)/rustup-init -y --no-modify-path --profile minimal \
	    --default-toolchain $(RUST_VER) -t aarch64-unknown-linux-musl

$(ALPINE)/cross.ini: tools/alpine-cross.ini | $(ALPINE)/root
	sed -e 's|@SYSROOT@|$(abspath $(ALPINE)/root)|g' -e 's|@RUSTC@|$(abspath $(RUSTC))|g' \
	    -e 's|@TOOLS@|$(abspath tools)|g' $< > $@

$(WL_SCANNER):
	mkdir -p $(WL_DIR)
	curl -fsSL https://gitlab.freedesktop.org/wayland/wayland/-/releases/$(WL_VER)/downloads/wayland-$(WL_VER).tar.xz | \
	    tar xJ -C $(WL_DIR)
	meson setup $(WL_DIR)/build $(WL_DIR)/wayland-$(WL_VER) --prefix=$(abspath $(WL_DIR)) --libdir=lib \
	    -Dlibraries=false -Ddocumentation=false -Dtests=false -Ddtd_validation=false
	ninja -C $(WL_DIR)/build install

$(ALPINE)/rootfs/usr/bin/cl-test: $(MESA_SRC)/build/build.ninja $(ALPINE)/cross.ini $(RUSTC) $(WL_SCANNER) tools/cl-test.c FORCE
	$(HOST_PATH) ninja -C $(MESA_SRC)/build src/compiler/clc/mesa_clc src/asahi/clc/asahi_clc \
	    src/compiler/spirv/vtn_bindgen2
	test -f $(MESA_A12)/build.ninja || $(HOST_PATH) meson setup $(MESA_A12) $(MESA_SRC) \
	    --cross-file $(ALPINE)/cross.ini -Dgallium-drivers=asahi -Dvulkan-drivers=asahi \
	    -Dgallium-rusticl=true -Dllvm=enabled -Dshared-llvm=enabled -Dplatforms=x11,wayland \
	    -Dglx=dri -Degl=enabled -Dgbm=enabled -Dgles1=enabled -Dgles2=enabled \
	    -Dopengl=true \
	    -Dmesa-clc=system -Dprecomp-compiler=system -Dmesa-clc-bundle-headers=enabled \
	    -Dstatic-libclc=all -Dbuildtype=release -Dprefix=/usr -Dlibdir=lib
	$(HOST_PATH) ninja -C $(MESA_A12)
	DESTDIR=$(abspath $(ALPINE)/rootfs) meson install -C $(MESA_A12) --no-rebuild --quiet --strip
	mkdir -p $(@D)
	PATH=$(LLVM_DIR)/bin:$$PATH $(A12_CC) -O2 -Wall -o $@ tools/cl-test.c -lOpenCL

clean:
	rm -f $(DTB) $(PP) $(MACHO) $(KERNELCACHE)
