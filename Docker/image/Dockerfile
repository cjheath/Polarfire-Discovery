# The build environment for the Discovery Kit's Linux and its programs: Ubuntu, Buildroot's host packages, and a RISC-V
# cross compiler (GCC with C and C++, glibc, a cross gdb) that Buildroot builds from source. Run "make image" in this
# folder's parent to build it. The compiler lives in /opt/sdk, and the image holds no Buildroot tree.
#
# Stage 1 (host-packages) is the base. Stage 2 (toolchain) builds the compiler with a small Buildroot configuration,
# toolchain_defconfig, and stage 3 (the last one) copies the compiler into a fresh copy of stage 1, so none of the sources
# or object files stay in the image.

ARG BASE=ubuntu:22.04@sha256:b000e69a50ff940390233025e7a337fb8469b509e2334fa4d018ac30f3e18cdb

FROM ${BASE} AS host-packages
ENV DEBIAN_FRONTEND=noninteractive
RUN apt-get update && apt-get install -y --no-install-recommends \
        build-essential ca-certificates git curl wget file patch perl python3 rsync cpio unzip bc \
        bzip2 xz-utils gawk bison flex gettext texinfo xxd \
        libncurses-dev libssl-dev uuid-dev libgnutls28-dev \
    && rm -rf /var/lib/apt/lists/*

FROM host-packages AS toolchain
ARG BUILDROOT_TAG
ARG EXTERNAL_TAG
# Buildroot refuses to run as root.
RUN useradd --create-home --uid 1000 builder
USER builder
WORKDIR /home/builder
RUN git clone -q --depth 1 -b ${BUILDROOT_TAG} https://gitlab.com/buildroot.org/buildroot.git buildroot \
 && git clone -q --depth 1 -b ${EXTERNAL_TAG} https://github.com/linux4microchip/buildroot-external-microchip.git external
COPY --chown=builder:builder toolchain_defconfig /home/builder/toolchain_defconfig
# "make prepare-sdk" builds a full "world" of the configuration, and this configuration holds only the toolchain.
RUN sed -i "s/@EXTERNAL_TAG@/${EXTERNAL_TAG}/g" /home/builder/toolchain_defconfig \
 && cd buildroot \
 && make BR2_EXTERNAL=/home/builder/external BR2_DEFCONFIG=/home/builder/toolchain_defconfig defconfig \
 && make prepare-sdk
USER root
# relocate-sdk.sh rewrites the build paths inside the toolchain, so the compiler can live in /opt/sdk.
RUN mv /home/builder/buildroot/output/host /opt/sdk && /opt/sdk/relocate-sdk.sh

FROM host-packages
# Tools for the programs you build, in this stage so that adding one does not rebuild the compiler: the device tree compiler turns
# the board's overlay sources into the .dtbo files that you load on the running board.
RUN apt-get update && apt-get install -y --no-install-recommends device-tree-compiler \
    && rm -rf /var/lib/apt/lists/*
ARG BUILDROOT_TAG
ARG EXTERNAL_TAG
LABEL org.opencontainers.image.title="Discovery Kit build environment" \
      buildroot.tag="${BUILDROOT_TAG}" buildroot.external.tag="${EXTERNAL_TAG}"
COPY --from=toolchain /opt/sdk /opt/sdk
ENV SDK=/opt/sdk \
    PATH=/opt/sdk/bin:$PATH \
    CROSS_COMPILE=riscv64-buildroot-linux-gnu-
# A container runs as the user that starts it, which has no entry in /etc/passwd here.
ENV HOME=/tmp
WORKDIR /work
