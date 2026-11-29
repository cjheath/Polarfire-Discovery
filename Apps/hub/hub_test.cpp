// hub_test.cpp runs the hub's tests on the board, through a UIO device.
//
//   hub_test [/dev/uioN] [--interactive]
//
// Load the hub's device tree overlay first (see README.md), which makes the device appear. The exit status is 0 when every check
// passes.

#include <cstdio>
#include <cstring>

#include "hub_tests.hpp"
#include "../common/uio_bus.hpp"

int main(int argc, char **argv)
{
    const char *device = "/dev/uio2";
    hub::TestOptions options;
    for (int i = 1; i < argc; ++i) {
        if (std::strcmp(argv[i], "--interactive") == 0)
            options.interactive = true;
        else
            device = argv[i];
    }

    UioBus bus(device, UioBus::FromDevice, hub::SlotBytes);
    if (!bus.ok()) {
        std::printf("cannot open and map %s\n", device);
        return 2;
    }
    return hub::runTests(bus, options) == 0 ? 0 : 1;
}
