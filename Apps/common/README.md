# Apps/common: code that more than one app uses

| File | What it is |
|---|---|
| `uio_bus.hpp` | `UioBus`, a bus for the board: it maps `/dev/uioN` at the offset that the kernel reports for the block ([UIO](../../Acronyms.md#uio) maps whole pages), and a thread waits for the interrupt, so `waitInterrupt(timeoutMs)` does not need `poll`. [`hub`](../hub/README.md) and [`dsp`](../dsp/README.md) include it |
| `load_overlay.sh` | loads a device-tree overlay into the running kernel through configfs and lists the UIO devices; run it as root on the board. The `load` rules of `hub` and `dsp` copy it to the board |

An app that includes `../common/uio_bus.hpp` sets `EXTRA_MOUNTS ?= $(abspath ../common):/common:ro` in its Makefile before `include ../apps.mk`, so that the compiler in the container finds the file.
