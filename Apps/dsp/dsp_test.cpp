// dsp_test.cpp runs the DSP port's tests on the board, through a UIO device.
//
//   dsp_test [/dev/uioN] [vector file] [--fft N] [--fir N]
//
// Load the DSP's device tree overlay first (see README.md), which makes the device appear. The vector file comes from
// tools/export_vectors.py; without it, the tests that compare results do not run. --fft and --fir limit how many vectors run. The exit
// status is 0 when every check passes. The tests take the FIR and FFT cores from the AN5165 demo's logic and give them back at the end.

#include <cstdio>
#include <cstdlib>
#include <cstring>

#include "../hub/uio_bus.hpp"
#include "dsp_tests.hpp"

int main(int argc, char **argv)
{
    const char *device = "/dev/uio3";
    dsp::TestOptions options;
    for (int i = 1; i < argc; ++i) {
        if (std::strcmp(argv[i], "--fft") == 0 && i + 1 < argc)
            options.maxFftVectors = static_cast<unsigned>(std::atoi(argv[++i]));
        else if (std::strcmp(argv[i], "--fir") == 0 && i + 1 < argc)
            options.maxFirCases = static_cast<unsigned>(std::atoi(argv[++i]));
        else if (std::strncmp(argv[i], "/dev/", 5) == 0)
            device = argv[i];
        else
            options.vectorFile = argv[i];
    }

    UioBus bus(device, UioBus::FromDevice, dsp::SlotBytes);
    if (!bus.ok()) {
        std::printf("cannot open and map %s\n", device);
        return 2;
    }
    return dsp::runTests(bus, options) == 0 ? 0 : 1;
}
