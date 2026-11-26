# Apps: programs for the board's Linux

This folder holds programs that run on the Discovery Kit's Linux, and `apps.mk`, which an app's Makefile includes to compile for the board
and copy a program to it. The programs here exercise the board's peripherals (see [`../Board/Peripherals.md`](../Board/Peripherals.md)).

## Build and run

You need the board running the Buildroot image (see [`../Linux/README.md`](../Linux/README.md)) with your public key in `/root/.ssh/authorized_keys`,
and the cross compiler that `make build-linux` in `../Linux` leaves in `build/buildroot/output/host`.

```
make all                    # compile every program
make run APP=lsram_test     # copy it to /tmp on the board and run it
```

`BOARD=root@192.168.1.50` names another address, and `CROSS=` names another toolchain prefix. The compiler runs on your computer today. A Docker image
that holds the toolchain and the build tools is planned, and `apps.mk` will run the compiler in it, so an app's Makefile will not change.

## Write your own

```
include ../apps.mk
all: myapp
```

Put `myapp.c` or `myapp.cpp` beside it, and `make run APP=myapp` compiles, copies and runs it.

## The programs

| Program | What it does |
|---|---|
| `lsram_test.c` | Writes four patterns to the 4 KB fabric RAM (`/dev/uio0`), reads them back and times 32-bit reads and writes |
| `dma_test.c` | Makes the fabric DMA controller (`/dev/uio1`) copy 256 bytes from a non-cached DDR buffer into the fabric RAM and back, and compares the data |
| `dma_dump.c` | Prints the first 128 bytes of the DMA controller's registers |

`dma_test` completes its first copy and then fails: see the DMA controller section of `../Board/Peripherals.md`. Restart the board
before you run it again.
