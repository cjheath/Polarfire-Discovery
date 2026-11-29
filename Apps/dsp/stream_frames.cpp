// stream_frames.cpp pushes frames through the board's streaming FFT, through the registers, and compares the bins bit for bit with the bins that Microchip's core gave in the
// ModelSim capture (tools/export_stream_frames.py writes the file; CoreIP/stream_capture describes the capture).
//
//   stream_frames /tmp/dsp_stream_frames.bin [/dev/uioN]
//
// The design needs the streaming FFT (DSP_STREAM=yes); load the DSP overlay first (make load in this folder). The program takes the cores from the demo's logic and gives them back.
// The exit status is 0 when every frame is bit-exact.

#include <cstdint>
#include <cstdio>
#include <cstring>
#include <vector>

#include "../common/uio_bus.hpp"
#include "dsp.hpp"

int main(int argc, char **argv)
{
    if (argc < 2) {
        std::printf("usage: %s <frames file> [/dev/uioN]\n", argv[0]);
        return 2;
    }
    const char *device = argc > 2 ? argv[2] : "/dev/uio3";
    std::FILE *f = std::fopen(argv[1], "rb");
    if (!f) {
        std::printf("cannot open %s\n", argv[1]);
        return 2;
    }
    std::uint32_t count = 0;
    if (std::fread(&count, 4, 1, f) != 1) return 2;
    UioBus bus(device, UioBus::FromDevice, dsp::SlotBytes);
    if (!bus.ok() || !dsp::present(bus) || !dsp::hasStreamFft(bus)) {
        std::printf("no DSP block with a streaming FFT at %s\n", device);
        return 2;
    }
    dsp::setOwner(bus, dsp::Owner::Linux);
    unsigned bad = 0, badBins = 0;
    for (std::uint32_t k = 0; k < count; ++k) {
        std::uint32_t inverse = 0;
        std::vector<std::int16_t> re(256), im(256), wantRe(256), wantIm(256), gotRe(256), gotIm(256);
        if (std::fread(&inverse, 4, 1, f) != 1 || std::fread(re.data(), 2, 256, f) != 256 || std::fread(im.data(), 2, 256, f) != 256 || std::fread(wantRe.data(), 2, 256, f) != 256 ||
            std::fread(wantIm.data(), 2, 256, f) != 256) {
            std::printf("the file ends inside frame %u\n", k);
            return 2;
        }
        dsp::sfft::flush(bus);
        if (!dsp::sfft::transform(bus, re.data(), im.data(), gotRe.data(), gotIm.data(), 1, inverse != 0)) {
            std::printf("frame %u: the streaming FFT did not answer\n", k);
            ++bad;
            continue;
        }
        unsigned wrong = 0;
        for (unsigned i = 0; i < 256; ++i) wrong += gotRe[i] != wantRe[i] || gotIm[i] != wantIm[i];
        if (wrong) {
            ++bad;
            badBins += wrong;
            if (bad <= 5) std::printf("frame %u (inverse %u): %u of 256 bins differ, first bin 0: got %d %d, expected %d %d\n", k, inverse, wrong, gotRe[0], gotIm[0], wantRe[0], wantIm[0]);
        }
        if (dsp::sfft::irqStatus(bus) & (1u << 4)) std::printf("frame %u: CORE_OVERFLOW is set\n", k);
    }
    std::fclose(f);
    dsp::setOwner(bus, dsp::Owner::An5165);
    std::printf("%u frames, %u not bit-exact (%u bins)\n", count, bad, badBins);
    return bad ? 1 : 0;
}
