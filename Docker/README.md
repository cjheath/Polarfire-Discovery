# Docker: the build environment for the board's Linux and programs

This folder builds a [Docker](../Acronyms.md#docker) image that holds everything you need to compile for the Discovery Kit's [RISC-V](../Acronyms.md#risc-v) Linux: Ubuntu, the host packages that
[Buildroot](../Acronyms.md#buildroot) needs, and a RISC-V cross compiler ([GCC](../Acronyms.md#gcc) 13 with C and C++, [glibc](../Acronyms.md#glibc) and a cross gdb). You build the image once. After that you compile your
programs in a new container of it each time, and the Linux build runs in a container of it too.

You build the image yourself, from sources, and the repository does not publish one: an image that holds [GPL](../Acronyms.md#gpl) software must come with the sources it was built from.

## Build the image

You need Docker, and you must be able to run it without `sudo` (on Linux, add yourself to the `docker` group). Then:

```
make image          # about 40 minutes on an Intel computer with 8 CPUs, about 100 minutes under Rosetta on an Apple Silicon Mac
make check          # compiles a C++ program for the board in a new container and shows that the result is a RISC-V program
```

The build needs the network and about 12 GB of disk while it runs. The image takes about 1 GB. Docker keeps the intermediate stage in its build cache, and
`docker builder prune` releases it.

The image is `polarfire-discovery-build`. Its tag names the Buildroot release and Microchip's external-tree release that built its compiler
(`tools/versions.mk` holds both), and `latest` points at the same image.

## What is in the image

| Part | Where |
|---|---|
| Ubuntu 22.04, pinned by digest in `image/Dockerfile` | the base |
| Buildroot's host packages (compilers, `git`, `curl`, `python3`, `bc`, `cpio`, the TLS and `ncurses` headers and so on) | the base |
| the RISC-V compiler, its sysroot (glibc, libstdc++) and a cross gdb | `/opt/sdk`, on `PATH` |

The compilers are `riscv64-buildroot-linux-gnu-gcc` and `riscv64-buildroot-linux-gnu-g++`, and the environment sets `CROSS_COMPILE` to the prefix. A command that you run with `docker run` has no shell, so type the full name there. Inside `make shell`, `${CROSS_COMPILE}g++` works. A container runs as you, with your user and group,
and `HOME` is `/tmp`.

The Dockerfile has three stages. The first installs the packages, the second builds only the compiler, with the small Buildroot configuration in
`image/toolchain_defconfig`, and the third copies the compiler into a fresh copy of the first. None of the sources or object files stay in the image.

## Compile your program

`Apps/apps.mk` already does this for the programs in `../Apps`. In your own Makefile, include `docker.mk` and put `$(IN_CONTAINER)` in front of the compiler:

```
include ../Docker/docker.mk

hello: hello.cpp
	$(IN_CONTAINER) riscv64-buildroot-linux-gnu-g++ -std=c++17 -o hello hello.cpp
```

The container mounts the current folder at `/work`, starts there, and Docker removes it when the command ends. `EXTRA_MOUNTS` adds the other folders that your program needs,
as `host-path:container-path` or `host-path:container-path:ro`, separated by spaces:

```
make hello EXTRA_MOUNTS="$HOME/work/strpp:/strpp:ro"
```

`make shell` here opens a shell in a new container, for trying commands.

## Build Linux in a container

`make build-linux LINUX=built` in `../Linux` runs Buildroot in a container of this image, with the compiler in `/opt/sdk`, so the first 25 minutes of a Buildroot build, the compiler, are not built again.
The Buildroot tree lives inside the container. The downloads go to `Linux/build/downloads` and the results to `Linux/images/built`, both folders on your computer. When you have checked
the result, `make discard-linux-build` removes the container and its 15 GB. See `../Linux/README.md`.

## Platform

`DOCKER_PLATFORM` is `linux/amd64`, which runs natively on an Intel or AMD computer and under [Rosetta](../Acronyms.md#rosetta) emulation on an Apple Silicon Mac. A test program compiled on both gave identical bytes.
Set `DOCKER_PLATFORM=linux/arm64` to build a native image on an Apple Silicon Mac. That build has not been tried.

## Variables

| Variable | Default | What it sets |
|---|---|---|
| `DOCKER_IMAGE` | `polarfire-discovery-build` | the image's name |
| `DOCKER_PLATFORM` | `linux/amd64` | the processor type of the image and its containers |
| `EXTRA_MOUNTS` | empty | more folders for `IN_CONTAINER` |

## If the build fails

- **`Cannot reach the Docker daemon`**: start Docker, or add yourself to the `docker` group and log in again.
- **A package is missing**: add it to the `apt-get install` list in `image/Dockerfile` and run `make image` again. Docker repeats that step and every step after it, and the compiler build comes after it.
- **The compiler build fails**: the log names the Buildroot package. `image/toolchain_defconfig` is its configuration.
