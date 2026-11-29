// dsp_owner.cpp shows or changes who owns the DSP block's FIR and FFT cores: the AN5165 demo's logic ("demo") or software ("linux").
//
//   dsp_owner [status | demo | linux] [/dev/uioN]
//
// Load the DSP's device tree overlay first (see README.md). Without a device, dsp_owner uses the UIO device that is named "dsp". Changing the
// owner resets the cores and empties their FIFOs. The demo needs its connect byte again when it gets the cores back. The exit status is 0
// when the command worked, and the owner that it prints is the one that the block reports afterwards.

#include <cstdio>
#include <cstring>
#include <string>

#include "../common/uio_bus.hpp"
#include "dsp.hpp"

namespace {

// Looks for the UIO device that the overlay named "dsp" and returns its path, or an empty string.
std::string findDevice()
{
    for (int n = 0; n < 16; ++n) {
        const std::string dir = "/sys/class/uio/uio" + std::to_string(n);
        std::FILE *f = std::fopen((dir + "/name").c_str(), "r");
        if (!f) continue;
        char name[64] = {};
        const bool got = std::fgets(name, sizeof name, f) != nullptr;
        std::fclose(f);
        if (got && std::strncmp(name, "dsp", 3) == 0 && (name[3] == '\n' || name[3] == '\0')) return "/dev/uio" + std::to_string(n);
    }
    return {};
}

int usage()
{
    std::printf("usage: dsp_owner [status | demo | linux] [/dev/uioN]\n");
    return 2;
}

}  // namespace

int main(int argc, char **argv)
{
    const char *command = "status";
    std::string device;
    for (int i = 1; i < argc; ++i) {
        if (std::strncmp(argv[i], "/dev/", 5) == 0) device = argv[i];
        else if (std::strcmp(argv[i], "status") == 0 || std::strcmp(argv[i], "demo") == 0 || std::strcmp(argv[i], "linux") == 0) command = argv[i];
        else return usage();
    }
    if (device.empty()) device = findDevice();
    if (device.empty()) {
        std::printf("no UIO device is named \"dsp\": load the overlay first\n");
        return 1;
    }

    UioBus bus(device.c_str(), UioBus::FromDevice, dsp::SlotBytes);
    if (!bus.ok()) {
        std::printf("cannot open and map %s\n", device.c_str());
        return 1;
    }
    if (!dsp::present(bus)) {
        std::printf("%s is not the DSP block (its ID register does not read DSP1)\n", device.c_str());
        return 1;
    }
    if (std::strcmp(command, "demo") == 0) dsp::setOwner(bus, dsp::Owner::An5165);
    else if (std::strcmp(command, "linux") == 0) dsp::setOwner(bus, dsp::Owner::Linux);

    const dsp::Owner now = dsp::owner(bus);
    std::printf("%s: the cores belong to %s\n", device.c_str(), now == dsp::Owner::Linux ? "software (linux)" : "the AN5165 demo's logic (demo)");
    const bool wanted = std::strcmp(command, "status") == 0 || (std::strcmp(command, "linux") == 0) == (now == dsp::Owner::Linux);
    return wanted ? 0 : 1;
}
