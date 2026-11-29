# Linux/Makefile fetches or builds Linux for the Discovery Kit, fetches the FPGA job that goes with
# it, writes the image to a microSD card, and opens the serial console. Run "make" here to list the
# targets. README.md explains the steps and the checks behind each target.
#
# LINUX selects which release you work with:
#   LINUX=prebuilt (the default) Microchip's Yocto image and job, tag v2025.03 (Linux 6.6)
#   LINUX=built                  the Buildroot image that "make build-linux" builds, with the job of
#                                reference design v2026.10 (Linux 6.18)

include ../tools/common.mk
include ../tools/versions.mk
include ../Docker/docker.mk

LINUX      ?= prebuilt
IMAGES     := images
GITHUB     := https://github.com
REF_REPO   := $(GITHUB)/polarfire-soc/polarfire-soc-discovery-kit-reference-design/releases/download

# Buildroot (LINUX=built): Microchip's external tree on top of Buildroot's own release.
BUILD      := build
BR_DIR     := $(BUILD)/buildroot
BR_EXT     := $(abspath $(BUILD)/buildroot-external-microchip)
BR_IMAGE   := $(BR_DIR)/output/images/sdcard.img

# BUILD_IN says where make build-linux runs Buildroot. docker (the default) runs it in a container of the image that ../Docker builds, with the
# compiler in that image, and leaves the results in $(BUILT) and the download cache in $(DOWNLOADS) (Buildroot calls it dl). host runs it on
# this computer and builds its own compiler (README.md lists the packages that it needs).
BUILD_IN        ?= docker
DOWNLOADS       := $(BUILD)/downloads
BUILT           := $(IMAGES)/built
LINUX_CONTAINER := polarfire-discovery-linux-build
ifeq ($(BUILD_IN),docker)
BR_IMAGE        := $(BUILT)/sdcard.img
endif

ifeq ($(LINUX),built)
JOB_TAG     := v2026.10
JOB_FILE    := MPFS_DISCOVERY_2026_10.tar
JOB_SHA     := ad7780b6e7a97ae0500c7cab677b965cacde19699614bad051bc9fc6cb0fc27d
JOB_DIR     := $(IMAGES)/job-built
JOB_UNPACK   = tar -xf $(IMAGES)/$(JOB_FILE) -C $(JOB_DIR)
SD_NEEDS    := $(BR_IMAGE)
SD_COPY      = --nobmap $(BR_IMAGE)
else
BSP_URL     := $(GITHUB)/polarfire-soc/meta-polarfire-soc-yocto-bsp/releases/download/v2025.03
WIC         := core-image-minimal-dev-mpfs-disco-kit.rootfs-20250328185614.wic
WIC_SHA     := 497123d4b23575b9207d0b075a2fe646033c345e3c3a92f8cef25763744d16c9
BMAP_SHA    := 633f77063c3a7965201f7aaf3cb19b913bb45e5ec2a3ec3bd3d58cdd91ddc4a1
JOB_TAG     := v2025.03
JOB_FILE    := MPFS_DISCOVERY.zip
JOB_SHA     := 6202487386318b2c8eafca9a497eb916d4c5ca0b04a5cfa8caacd4b5079286fb
JOB_DIR     := $(IMAGES)/job
JOB_UNPACK   = unzip -oq $(IMAGES)/$(JOB_FILE) -d $(JOB_DIR)
SD_NEEDS    := $(IMAGES)/$(WIC).gz
SD_COPY      = --bmap $(IMAGES)/$(WIC).bmap $(IMAGES)/$(WIC).gz
endif

# The job holds the FPGA design and the HSS boot loader, and "make program" writes it to the board.
DEFAULT_JOB := $(JOB_DIR)/MPFS_DISCOVERY.job
include ../Libero/libero.mk

# The console is the second port of the board's FlashPro5 (UART C, MMUART4).
PORT ?= $(firstword $(wildcard /dev/serial/by-id/*FlashPro5*-if02-port0))
BAUD ?= 115200
SUDO ?= sudo

.PHONY: help fetch-linux fetch-job build-linux discard-linux-build sd ports console

help:
	@echo "Linux on the Discovery Kit (see README.md). LINUX=$(LINUX); LINUX=built selects the Buildroot image"
	@echo "  make fetch-job      download Microchip's FPGA job (design + HSS) $(JOB_TAG) into $(JOB_DIR)/"
	@echo "  make fetch-linux    download Microchip's prebuilt Linux image (LINUX=prebuilt) into $(IMAGES)/"
	@echo "  make build-linux    build Linux 6.18 with Buildroot (LINUX=built; an hour or more): BUILD_IN=$(BUILD_IN), results in $(if $(filter docker,$(BUILD_IN)),$(BUILT)/,$(BR_DIR)/output/images/)"
	@echo "  make discard-linux-build   remove the container that holds the build tree (BUILD_IN=docker), after you have checked the results"
	@echo "  make sd DEVICE=/dev/sdX CONFIRM=yes   write the image to a removable microSD card (erases it)"
	@echo "  make ports          list the board's serial ports"
	@echo "  make console        open the Linux console ($(BAUD) baud) on PORT"
	@echo ""
	@$(MAKE) --no-print-directory libero-help

fetch-job: $(DEFAULT_JOB)

$(DEFAULT_JOB):
	mkdir -p $(JOB_DIR)
	curl -fL --progress-bar -o $(IMAGES)/$(JOB_FILE) $(REF_REPO)/$(JOB_TAG)/$(JOB_FILE)
	echo "$(JOB_SHA)  $(IMAGES)/$(JOB_FILE)" | $(SHA256) -c - \
	    || { rm -f $(IMAGES)/$(JOB_FILE); echo "The download does not match the recorded checksum"; exit 1; }
	$(JOB_UNPACK) && rm $(IMAGES)/$(JOB_FILE)

ifeq ($(LINUX),built)
fetch-linux:
	@echo "LINUX=built has no download: run make build-linux"; exit 1
else
fetch-linux: $(IMAGES)/$(WIC).gz

$(IMAGES)/$(WIC).gz:
	mkdir -p $(IMAGES)
	curl -fL --progress-bar -o $(IMAGES)/$(WIC).bmap $(BSP_URL)/$(WIC).bmap
	curl -fL --progress-bar -o $@.part $(BSP_URL)/$(WIC).gz
	echo "$(BMAP_SHA)  $(IMAGES)/$(WIC).bmap" | $(SHA256) -c - && echo "$(WIC_SHA)  $@.part" | $(SHA256) -c - \
	    || { rm -f $@.part $(IMAGES)/$(WIC).bmap; echo "A download does not match the recorded checksum"; exit 1; }
	mv $@.part $@
endif

ifeq ($(BUILD_IN),docker)
# The container idles (sleep infinity) and each make build-linux runs the build steps in it with docker exec, in /tmp/build inside its own
# file system. A stopped or changed build resumes with make build-linux, because the steps check what is done, and you can look inside with
# docker exec -it. make discard-linux-build removes the container and its 15 GB.
# Microchip's defconfig, development.fragment and external-toolchain.fragment are joined (a later line wins), and BR2_DL_DIR points at /downloads.
CONTAINER_BUILD = set -e; mkdir -p /tmp/build; cd /tmp/build; \
    test -d buildroot || git clone -q --depth 1 -b $$BR_TAG https://gitlab.com/buildroot.org/buildroot.git buildroot; \
    test -d external || git clone -q --depth 1 -b $$BR_EXT_TAG https://github.com/linux4microchip/buildroot-external-microchip.git external; \
    cat external/configs/mpfs_discovery_kit_defconfig /linux/development.fragment /linux/external-toolchain.fragment >combined_defconfig; \
    echo BR2_DL_DIR=\"/downloads\" >>combined_defconfig; \
    cd buildroot; make BR2_EXTERNAL=/tmp/build/external BR2_DEFCONFIG=/tmp/build/combined_defconfig defconfig; make; \
    cd output/images; cp sdcard.img sdcard.img.bmap Image mpfs_discovery_kit.itb payload.bin /results/; cp ../../.config /results/buildroot.config

build-linux:
	@docker image inspect $(DOCKER_IMAGE):latest >/dev/null 2>&1 || { echo "No image $(DOCKER_IMAGE): run make image in ../Docker, or use BUILD_IN=host"; exit 1; }
	mkdir -p $(DOWNLOADS) $(BUILT)
	@docker container inspect $(LINUX_CONTAINER) >/dev/null 2>&1 || docker run -d --name $(LINUX_CONTAINER) --platform $(DOCKER_PLATFORM) -u $$(id -u):$$(id -g) \
	    -v "$(abspath $(DOWNLOADS))":/downloads -v "$(abspath $(BUILT))":/results -v "$(CURDIR)":/linux:ro \
	    $(DOCKER_IMAGE):latest sleep infinity >/dev/null
	@docker start $(LINUX_CONTAINER) >/dev/null
	docker exec -e BR_TAG=$(BR_TAG) -e BR_EXT_TAG=$(BR_EXT_TAG) $(LINUX_CONTAINER) sh -c '$(CONTAINER_BUILD)'
	@ls -l $(BR_IMAGE)
else
# build-linux clones the two trees at their tags, then configures and builds. Buildroot downloads
# the kernel and every package it needs, so it needs the network, about 20 GB of disk and an hour
# or more. README.md lists the Ubuntu packages it needs. PYTHON is unset for Buildroot's own tools, and WGETRC
# points at an empty file ($(BUILD)/wgetrc), because a ~/.wgetrc that mirrors sites (convert_links) makes Buildroot's "wget -O" fail.
build-linux:
	test -d $(BR_EXT) || git clone -q --depth 1 -b $(BR_EXT_TAG) $(GITHUB)/linux4microchip/buildroot-external-microchip $(BR_EXT)
	test -d $(BR_DIR) || git clone -q --depth 1 -b $(BR_TAG) https://gitlab.com/buildroot.org/buildroot.git $(BR_DIR)
	touch $(BUILD)/wgetrc
	cd $(BR_DIR) && env -u PYTHON WGETRC=$(abspath $(BUILD))/wgetrc $(MAKE) BR2_EXTERNAL=$(BR_EXT) mpfs_discovery_kit_defconfig && env -u PYTHON WGETRC=$(abspath $(BUILD))/wgetrc $(MAKE)
	@ls -l $(BR_IMAGE)
endif

discard-linux-build:
	docker rm -f $(LINUX_CONTAINER)

$(BR_IMAGE):
	@echo "No $(BR_IMAGE): run make build-linux first"; exit 1

# sd writes only to a whole removable disk that nothing has mounted, and only with CONFIRM=yes.
# It needs bmaptool (Ubuntu: sudo apt install bmap-tools).
sd: $(SD_NEEDS)
	@test -n "$(DEVICE)" || { echo "Name the card: make sd DEVICE=/dev/sdX (lsblk lists the disks)"; exit 1; }
	@test -b "$(DEVICE)" -a "$$(cat /sys/block/$$(basename $(DEVICE))/removable 2>/dev/null)" = 1 \
	    || { echo "$(DEVICE) is not a whole removable disk: refusing (a card in a built-in reader may need a USB reader)"; exit 1; }
	@! grep -q "^$(DEVICE)" /proc/mounts || { echo "$(DEVICE) has mounted partitions: unmount them first"; exit 1; }
	@lsblk -dno NAME,SIZE,MODEL $(DEVICE)
	@test "$(CONFIRM)" = yes || { echo "Nothing written. This erases everything on $(DEVICE). To go ahead: make sd DEVICE=$(DEVICE) CONFIRM=yes"; exit 1; }
	$(SUDO) bmaptool copy $(SD_COPY) $(DEVICE)

ports:
	@ls -l /dev/serial/by-id/ 2>/dev/null | grep -i FlashPro5 || echo "No FlashPro5 serial ports: is the board's USB cable (J4) connected?"

console:
	@test -c "$(PORT)" || { echo "No console port. make ports lists them; set PORT=/dev/ttyUSBn"; exit 1; }
	$(PYTHON) -m serial.tools.miniterm --eol CR $(PORT) $(BAUD)
