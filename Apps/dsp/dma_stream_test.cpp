// dma_stream_test.cpp makes the fabric DMA controller (/dev/uio1) stream samples from DDR into the FIR through the DSP's DMA window and the filter's results back out to DDR,
// and compares them with the results that the register path gives for the same samples.
//
//   dma_stream_test [/dev/uio3 (the dsp device)] [/dev/uio1 (the DMA controller)] [samples (default 512, at most 1024)]
//
// Load the DSP overlay first (make load in this folder), and use a design with the DMA window (DSP_DMA=yes, see README.md). The test takes the cores from the demo's logic and gives
// them back at the end. Each transfer is one descriptor with incrementing addresses, no more than 4 KB, which waits for its interrupt.
// Every transfer is a whole number of 64-bit words: the MSS and the interconnect move the DMA's 32-bit beats in 64-bit words, so a transfer of an odd number of
// beats reads one more beat than it asks for, and writes one more with its byte strobe 0. The number of samples must be even, and the test reads one result more than
// there are when their number is odd: that last word is 0, and RESULT_UNDERFLOW is the only flag allowed to come of it.

#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <ctime>
#include <vector>

#include <fcntl.h>
#include <poll.h>
#include <sys/mman.h>
#include <unistd.h>

#include "../common/uio_bus.hpp"
#include "dsp.hpp"
#include "dsp_tests.hpp"

namespace {

constexpr std::uint32_t RegStart = 0x04, RegInt0Status = 0x10, RegInt0Mask = 0x14, RegInt0Clear = 0x18, RegDesc0 = 0x60;
// DESCRIPTOR_VALID, DEST_DATA_READY, SOURCE_DATA_VALID, INTR_ON_PROCESS, and incrementing destination and source.
constexpr std::uint32_t Armed = (1u << 15) | (1u << 14) | (1u << 13) | (1u << 12) | (1u << 2) | 1u;
constexpr std::uint32_t DdrNonCached = 0xC8000000u;   // the physical address of /dev/udmabuf-ddr-nc0
constexpr std::uint32_t FirWindow = 0x60020000u;
constexpr std::uint32_t OutputOffset = 0x4000;          // where in the DDR buffer the results go

double microseconds(const timespec &a, const timespec &b) { return (b.tv_sec - a.tv_sec) * 1e6 + (b.tv_nsec - a.tv_nsec) * 1e-3; }

class DmaController {
public:
    explicit DmaController(const char *path)
    {
        fd_ = ::open(path, O_RDWR | O_SYNC);
        if (fd_ < 0) return;
        void *map = ::mmap(nullptr, 0x1000, PROT_READ | PROT_WRITE, MAP_SHARED, fd_, 0);
        if (map == MAP_FAILED) return;
        regs_ = static_cast<volatile std::uint32_t *>(map);
        regs_[RegInt0Mask / 4] = 0xF;   // without the mask, the controller stops after one copy
    }
    bool ok() const { return regs_ != nullptr; }

    // One incrementing copy of bytes (a multiple of 4, at most 4096); waits for its interrupt. Returns the time it took in microseconds, or a negative number on an error.
    double copy(std::uint32_t source, std::uint32_t destination, std::uint32_t bytes)
    {
        volatile std::uint32_t *d = regs_ + RegDesc0 / 4;
        d[1] = bytes;
        d[2] = source;
        d[3] = destination;
        d[4] = 0;
        d[0] = Armed;
        timespec t0, t1;
        clock_gettime(CLOCK_MONOTONIC, &t0);
        regs_[RegStart / 4] = 1;
        pollfd p{fd_, POLLIN, 0};
        if (::poll(&p, 1, 2000) <= 0) {
            std::printf("  no interrupt within 2 s: status %08x\n", regs_[RegInt0Status / 4]);
            return -1;
        }
        std::uint32_t events;
        if (::read(fd_, &events, 4) != 4) return -1;
        clock_gettime(CLOCK_MONOTONIC, &t1);
        const std::uint32_t status = regs_[RegInt0Status / 4];
        if (status & 0xE) {   // the kernel's handler clears only the completion event
            std::printf("  error event: status %08x\n", status);
            regs_[RegInt0Clear / 4] = status & 0xE;
            return -1;
        }
        return microseconds(t0, t1);
    }

private:
    int fd_ = -1;
    volatile std::uint32_t *regs_ = nullptr;
};

}  // namespace

int main(int argc, char **argv)
{
    const char *dspDevice = argc > 1 ? argv[1] : "/dev/uio3";
    const char *dmaDevice = argc > 2 ? argv[2] : "/dev/uio1";
    const unsigned n = argc > 3 ? static_cast<unsigned>(std::atoi(argv[3])) : 512;
    if (n <= dsp::fir::Latency || n > 1024 || (n & 1)) {
        std::printf("samples must be even, between %u and 1024\n", dsp::fir::Latency + 1);
        return 2;
    }
    const unsigned results = n - dsp::fir::Latency;
    const unsigned readWords = results + (results & 1);   // a whole number of 64-bit words

    UioBus bus(dspDevice, UioBus::FromDevice, dsp::SlotBytes);
    DmaController dma(dmaDevice);
    const int bufferFd = ::open("/dev/udmabuf-ddr-nc0", O_RDWR | O_SYNC);
    if (!bus.ok() || !dma.ok() || bufferFd < 0) {
        std::printf("cannot open and map %s, %s and /dev/udmabuf-ddr-nc0\n", dspDevice, dmaDevice);
        return 2;
    }
    void *map = ::mmap(nullptr, 0x10000, PROT_READ | PROT_WRITE, MAP_SHARED, bufferFd, 0);
    if (map == MAP_FAILED) { std::perror("mmap"); return 2; }
    volatile std::uint32_t *buffer = static_cast<volatile std::uint32_t *>(map);

    int failures = 0, checks = 0;
    auto check = [&](bool condition, const char *what) {
        ++checks;
        if (!condition) ++failures;
        std::printf("%s  %s\n", condition ? "ok  " : "FAIL", what);
    };

    check(dsp::present(bus) && dsp::hasDmaPort(bus), "the design has the DSP's DMA window");
    if (!dsp::hasDmaPort(bus)) return 1;

    std::vector<std::int16_t> samples(n), coefficients(dsp::NumCoefficients), reference(results);
    std::uint32_t x = 0x13579bd;
    for (auto &s : samples) {
        x = x * 1664525u + 1013904223u;
        s = static_cast<std::int16_t>(static_cast<int>((x >> 16) % 16001) - 8000);
    }
    for (unsigned i = 0; i < coefficients.size(); ++i) coefficients[i] = static_cast<std::int16_t>(static_cast<int>(i * 53) % 401 - 200);
    auto freshFilter = [&]() {
        dsp::setOwner(bus, dsp::Owner::An5165);
        dsp::setOwner(bus, dsp::Owner::Linux);
        return dsp::fir::loadCoefficients(bus, coefficients.data());
    };

    check(freshFilter() && dsp::fir::process(bus, samples.data(), reference.data(), n), "the registers give the filter's results");
    check(freshFilter(), "the filter loads its coefficients again after a reset");
    dsp::fir::run(bus, true);

    for (unsigned i = 0; i < n; ++i) buffer[i] = static_cast<std::uint16_t>(samples[i]);
    for (unsigned i = 0; i < readWords; ++i) buffer[OutputOffset / 4 + i] = 0xDEADBEEF;
    const double inUs = dma.copy(DdrNonCached, FirWindow, n * 4);
    check(inUs > 0, "the DMA controller copies the samples into the FIR window");
    if (inUs > 0) std::printf("      %u samples in %.1f us\n", n, inUs);

    for (unsigned spin = 0; spin < 2000000 && dsp::fir::outLevel(bus) < results; ++spin) {}
    check(dsp::fir::outLevel(bus) == results, "the FIR's result FIFO holds every result");
    check(!dsp::dmaPortError(bus) && (dsp::fir::irqStatus(bus) & (dsp::irq::SampleOverrun | dsp::irq::ResultUnderflow)) == 0, "the window flagged no error");

    const double outUs = dma.copy(FirWindow, DdrNonCached + OutputOffset, readWords * 4);
    check(outUs > 0, "the DMA controller copies the results out of the FIR window");
    if (outUs > 0) std::printf("      %u results out in %.1f us\n", readWords, outUs);
    unsigned wrong = 0;
    for (unsigned i = 0; i < results; ++i) wrong += static_cast<std::int16_t>(buffer[OutputOffset / 4 + i]) != reference[i];
    check(wrong == 0 && (readWords == results || buffer[OutputOffset / 4 + results] == 0), "and they are the results that the registers gave (the extra word is 0)");
    check(dsp::fir::outLevel(bus) == 0, "the result FIFO is empty");
    std::printf("      STREAM_STATUS error %d, FIR IRQ_STATUS %02x\n", dsp::dmaPortError(bus) ? 1 : 0, dsp::fir::irqStatus(bus));
    const std::uint32_t flags = dsp::fir::irqStatus(bus);
    check(!dsp::dmaPortError(bus) && (flags & dsp::irq::SampleOverrun) == 0 && ((flags & dsp::irq::ResultUnderflow) != 0) == (readWords != results),
          "the window flagged no error, and RESULT_UNDERFLOW only for the extra word");

    // The link, with the streaming FFT of the design: 1024 samples through the FIR, whose 985 results go straight into the streaming FFT; three whole frames come out.
    if (dsp::hasStreamFft(bus)) {
        constexpr unsigned M = 1024, Frames = (M - dsp::fir::Latency) / dsp::FftPoints;
        std::vector<std::int16_t> input(M), filtered(M - dsp::fir::Latency);
        for (auto &v : input) {
            x = x * 1664525u + 1013904223u;
            v = static_cast<std::int16_t>(static_cast<int>((x >> 16) % 16001) - 8000);
        }
        check(freshFilter() && dsp::fir::process(bus, input.data(), filtered.data(), M), "the registers give the filter's 985 results for the link test");
        check(freshFilter(), "the filter loads its coefficients before the link test");
        dsp::setLink(bus, true);
        dsp::fir::run(bus, true);
        dsp::sfft::run(bus, true, false);
        for (unsigned i = 0; i < M; ++i) buffer[i] = static_cast<std::uint16_t>(input[i]);
        check(dma.copy(DdrNonCached, FirWindow, M * 4) > 0, "the DMA controller copies 1024 samples into the FIR window with the link on");
        for (unsigned spin = 0; spin < 4000000 && dsp::sfft::outLevel(bus) < Frames * dsp::FftPoints; ++spin) {}
        check(dsp::sfft::outLevel(bus) == Frames * dsp::FftPoints, "the streaming FFT puts out three whole frames");
        std::vector<std::int16_t> binRe(Frames * dsp::FftPoints), binIm(Frames * dsp::FftPoints), inRe(filtered.begin(), filtered.begin() + Frames * dsp::FftPoints),
            inIm(Frames * dsp::FftPoints, 0);
        const std::size_t got = dsp::sfft::pullBins(bus, binRe.data(), binIm.data(), binRe.size());
        check(got == binRe.size(), "and all 768 bins can be read");
        const double error = dsp::streamError(inRe, inIm, binRe, binIm, Frames, false);
        std::printf("      the largest difference from the transform of the filter's results is %.1f counts\n", error);
        check(error <= 6.0, "the bins are the transform of the FIR's results, so the link feeds the real streaming FFT correctly");
        check((dsp::sfft::irqStatus(bus) & dsp::irq::SampleOverrun) == 0 && !dsp::dmaPortError(bus), "no sample was lost on the way");
        dsp::setLink(bus, false);
    }

    // Both transfers together, on descriptors 0 and 1, would need the second descriptor: dsp::Stream will do that (see HANDOFF.md).
    dsp::setOwner(bus, dsp::Owner::An5165);
    std::printf("%d checks, %d failed\n", checks, failures);
    return failures == 0 ? 0 : 1;
}
