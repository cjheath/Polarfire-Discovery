# Apps/hub: the hub's C++ interface and its tests

The hub is a block of fabric logic that the board's Linux reaches through FIC3: an identity, scratch registers, a counter with a timer
interrupt, and the DIP switches and push buttons (`../../Lib/rtl/hub_regs.sv` documents the registers). This folder holds the C++ side.

| File | What it is |
|---|---|
| `hub.hpp` | `namespace hub`: the register map (`hub::reg`, `hub::irq`) and functions such as `hub::counter(bus)` and `hub::armTimer(bus, counts)`. It depends on nothing but `<cstdint>` |
| `uio_bus.hpp` | `UioBus`, a bus for the board: it maps `/dev/uioN` at the offset that the kernel reports for the block (UIO maps whole pages, and the hub is at `0x500` in its page), and a thread waits for the interrupt, so `waitInterrupt(timeoutMs)` does not need `poll` |
| `hub_tests.hpp` | `hub::runTests(bus, options)`: the tests, written for any bus |
| `hub_test.cpp` | the board program: `UioBus` plus `runTests` |
| `hub.dtso`, `load_overlay.sh` | the device-tree overlay that adds the hub's UIO device to the running kernel, and the script that loads it |
| `sim/` | the same tests on the HDL: a Verilator model of `hub_regs`, and a C++ harness with a `SimBus` |

A bus is any type with `std::uint32_t read(std::uint32_t offset)` and `void write(std::uint32_t offset, std::uint32_t value)`, where the offset counts bytes
in the hub's register slot. The tests also use `bool waitInterrupt(int timeoutMs)` and `void enableInterrupt()`. A level interrupt that comes through UIO can arrive once more with nothing pending after you clear the event and enable it again: the PLIC keeps a pending bit
while the kernel masks the source. A handler checks the hub's status register and ignores such an interrupt, and `hub::waitEvent()` does that for the tests.
A peripheral keeps no state of its own and
does not depend on another peripheral: the bus holds the file descriptor, the mapping and the interrupt thread.

## Run the tests in simulation

You need Verilator 5 and a C++ compiler.

```
make sim             # builds the model, runs the board's tests on it, then checks that the DIP switches and buttons work
make sim-selftest    # the same tests must fail on a model with a broken interrupt clear
```

## Run the tests on the board

The hub must be in the board's fabric design, and Linux must be running. The steps, which no board has run yet:

```
cd ../../Board
make ref-build REF_DEMO= REF_HSS=yes HUB=yes REF_BUILD=build/hub       # the base design plus the hub (see ../../Board/README.md)
make program REF_BUILD=build/hub CONFIRM=yes                           # uses one programming cycle
cd ../Apps/hub
make load                          # compiles hub.dtbo, copies it to the board and loads it; it lists the UIO devices, and the hub is "hub"
make run APP=hub_test ARGS=/dev/uio2                      # use the number that make load shows for "hub"
make run APP=hub_test ARGS="/dev/uio2 --interactive"      # also asks you to flip a DIP switch and press a button
```

`rmdir /sys/kernel/config/device-tree/overlays/hub` on the board unloads the overlay.
