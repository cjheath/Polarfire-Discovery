# Apps: programs for the board's Linux

This folder holds programs that run on the Discovery Kit's Linux, and `apps.mk`, which an app's Makefile includes to compile for the board
and copy a program to it. The programs here exercise the board's peripherals (see [`../Board/Peripherals.md`](../Board/Peripherals.md)).

## Build and run

To compile you need [Docker](../Acronyms.md#docker) and the build image: run `make image` in [`../Docker`](../Docker/README.md) once. To run a program you need the board
running the [Buildroot](../Acronyms.md#buildroot) image (see [`../Linux/README.md`](../Linux/README.md)) with your public key in `/root/.ssh/authorized_keys`.

```
make all                    # compile every program
make run APP=lsram_test     # on your computer: copy it to /tmp on the board and run it
make push APP=lsram_test    # on your computer: only copy it
/tmp/lsram_test             # on the board, after make push or make run has copied it there
```

`BOARD=root@192.168.1.50` names another address. `apps.mk` runs the compiler in a new container of the build image, as you, with the program's folder
mounted, and Docker removes the container afterwards. `EXTRA_MOUNTS="$HOME/work/strpp:/strpp:ro"` adds folders that a program needs, such as a library
you keep elsewhere. `TOOLCHAIN=local` uses the compiler that `make build-linux` in `../Linux` leaves in `build/buildroot/output/host` instead, and `CROSS=`
names another toolchain's prefix.

## Write your own

```
include ../apps.mk
all: myapp
```

Put `myapp.c` or `myapp.cpp` beside it, and `make run APP=myapp` compiles, copies and runs it.

## The programs

| Program | What it does |
|---|---|
| `lsram_test.c` | Writes four patterns to the 4 KB fabric [RAM](../Acronyms.md#ram) (`/dev/uio0`), reads them back and times 32-bit reads and writes |
| `dma_test.c` | Makes the fabric [DMA](../Acronyms.md#dma) controller (`/dev/uio1`) copy 256 bytes from a non-cached [DDR](../Acronyms.md#ddr) buffer into the fabric RAM and back, and compares the data |
| `dma_dump.c` | Prints the first 128 bytes of the DMA controller's registers |

`dma_test to-fabric 1000` copies 256 bytes 1000 times and waits for the interrupt of each copy. The DMA controller section of `../Board/Peripherals.md`
explains the interrupt mask that it sets and how the kernel's driver clears the event.
