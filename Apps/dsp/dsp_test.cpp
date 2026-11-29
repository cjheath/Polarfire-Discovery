// dsp_test.cpp runs the DSP port's tests on the board, through a UIO device.
//
//   dsp_test [/dev/uioN] [vector file] [--fft N] [--fir N]
//
// Load the DSP's device tree overlay first (see README.md), which makes the device appear. The vector file comes from
// tools/export_vectors.py; without it, the tests that compare results do not run. --fft and --fir limit how many vectors run. The exit
// status is 0 when every check passes. The tests take the FIR and FFT cores from the AN5165 demo's logic and give them back at the end.

#include <cstdio>
#include <cstdlib>
#include <chrono>
#include <cstring>
#include <thread>

#include "../common/uio_bus.hpp"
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
    // Measure the cores' clock against the system clock: UPTIME counts its cycles.
    const auto t0 = std::chrono::steady_clock::now();
    const std::uint32_t c0 = dsp::uptime(bus);
    std::this_thread::sleep_for(std::chrono::milliseconds(200));
    const std::uint32_t c1 = dsp::uptime(bus);
    const auto t1 = std::chrono::steady_clock::now();
    const double seconds = std::chrono::duration<double>(t1 - t0).count();
    const double measured = static_cast<std::uint32_t>(c1 - c0) / seconds;
    const double nominal = dsp::clockHz(bus);
    std::printf("measured core clock: %.3f MHz (CLOCK_HZ says %.3f MHz)\n", measured / 1e6, nominal / 1e6);
    if (measured < nominal * 0.98 || measured > nominal * 1.02) {
        std::printf("FAIL  the core clock is not within 2%% of CLOCK_HZ\n");
        return 1;
    }
    return dsp::runTests(bus, options) == 0 ? 0 : 1;
}
