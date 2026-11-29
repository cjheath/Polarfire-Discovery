# Apps/hub: the hub's C++ interface and its tests

The hub is a block of fabric logic that the board's Linux reaches through FIC3: an identity, scratch registers, a counter with a timer
interrupt, and the [DIP](../../Acronyms.md#dip) switches and push buttons (`../../Lib/rtl/hub_regs.sv` documents the registers). This folder holds the C++ side.

| File | What it is |
|---|---|
| `hub.hpp` | `namespace hub`: the register map (`hub::reg`, `hub::irq`) and functions such as `hub::counter(bus)` and `hub::armTimer(bus, counts)`. It depends on nothing but `<cstdint>` |
| `../common/uio_bus.hpp` | `UioBus`, a bus for the board (shared with the other apps): it maps `/dev/uioN` at the offset that the kernel reports for the block ([UIO](../../Acronyms.md#uio) maps whole pages, and the hub is at `0x500` in its page), and a thread waits for the interrupt, so `waitInterrupt(timeoutMs)` does not need `poll` |
| `hub_tests.hpp` | `hub::runTests(bus, options)`: the tests, written for any bus |
| `hub_test.cpp` | the board program: `UioBus` plus `runTests` |
| `hub.dtso` | the device-tree overlay that adds the hub's UIO device to the running kernel; `../common/load_overlay.sh` loads it |
| `sim/` | the same tests on the [HDL](../../Acronyms.md#hdl): a Verilator model of `hub_regs`, and a C++ harness with a `SimBus` |

A bus is any type with `std::uint32_t read(std::uint32_t offset)` and `void write(std::uint32_t offset, std::uint32_t value)`, where the offset counts bytes
in the hub's register slot. The tests also use `bool waitInterrupt(int timeoutMs)` and `void enableInterrupt()`. A level interrupt that comes through UIO can arrive once more with nothing pending after you clear the event and enable it again: the [PLIC](../../Acronyms.md#plic) keeps a pending bit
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

The hub must be in the board's fabric design, and Linux must be running. The steps:

```
cd ../../Board
make ref-build REF_DEMO= REF_HSS=yes HUB=yes REF_BUILD=build/hub       # the base design plus the hub (see ../../Board/README.md)
make program REF_BUILD=build/hub CONFIRM=yes                           # uses one programming cycle
cd ../Apps/hub
make load                          # on your computer: compiles hub.dtbo, copies it to the board and loads it; it lists the UIO devices, and the hub is "hub"
make run APP=hub_test ARGS=/dev/uio2                      # on your computer: copy hub_test and run it (use the number that make load shows for "hub")
make run APP=hub_test ARGS="/dev/uio2 --interactive"      # also asks you to flip a DIP switch and press a button
```

The commands that `make load` and `make run` run on the board, for when you are logged in to it (the files must be in `/tmp` already: `make load` and
`make run` copy them there):

```
sh /tmp/load_overlay.sh /tmp/hub.dtbo        # loads the overlay and lists the UIO devices
/tmp/hub_test /dev/uio2                      # the tests
/tmp/hub_test /dev/uio2 --interactive
rmdir /sys/kernel/config/device-tree/overlays/hub     # unloads the overlay: /dev/uioN of the hub goes away, and the fabric keeps running
```
