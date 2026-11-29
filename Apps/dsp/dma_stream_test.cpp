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
#include <sys/mman.h>
#include <unistd.h>

#include "../common/dma_controller.hpp"
#include "../common/uio_bus.hpp"
#include "dsp.hpp"
#include "dsp_stream.hpp"
#include "dsp_tests.hpp"

namespace {

constexpr std::uint32_t DdrNonCached = 0xC8000000u;   // the physical address of /dev/udmabuf-ddr-nc0
constexpr std::uint32_t FirWindow = dsp::WindowBase;
constexpr std::uint32_t OutputOffset = 0x4000;          // where in the DDR buffer the results go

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

    // dsp::Stream: blocks of samples in and results out on descriptors 0 and 1 together, compared with the registers' results for the same samples.
    for (const unsigned block : {64u, 336u}) {
        constexpr unsigned Blocks = 24;
        const unsigned pairs = Blocks + dsp::Stream<UioBus>::Lag, total = pairs * block;
        std::vector<std::int16_t> input(total, 0), expected(total - dsp::fir::Latency), results(block);
        for (unsigned i = 0; i < Blocks * block; ++i) {
            x = x * 1664525u + 1013904223u;
            input[i] = static_cast<std::int16_t>(static_cast<int>((x >> 16) % 16001) - 8000);
        }
        char what[96];
        std::snprintf(what, sizeof what, "the registers give the filter's results for %u blocks of %u samples", pairs, block);
        check(freshFilter() && dsp::fir::process(bus, input.data(), expected.data(), total), what);
        check(freshFilter(), "the filter loads its coefficients before the stream");
        dsp::Stream<UioBus> stream(bus, dma, buffer, DdrNonCached, block);
        bool streamed = stream.begin();
        unsigned delivered = 0, wrong = 0;
        timespec t0, t1;
        clock_gettime(CLOCK_MONOTONIC, &t0);
        for (unsigned b = 0; streamed && b < pairs; ++b) {
            streamed = stream.submit(input.data() + b * block);
            if (streamed && b >= 1) {   // collect the pair before this one, while this one runs
                const auto got = stream.collect(results.data());
                streamed = got != dsp::Stream<UioBus>::Result::Failed;
                if (got == dsp::Stream<UioBus>::Result::Ok)
                    for (unsigned i = 0; i < block; ++i) wrong += results[i] != expected[delivered * block + i];
                delivered += got == dsp::Stream<UioBus>::Result::Ok;
            }
        }
        if (streamed) {
            const auto got = stream.collect(results.data());
            streamed = got != dsp::Stream<UioBus>::Result::Failed;
            if (got == dsp::Stream<UioBus>::Result::Ok) {
                for (unsigned i = 0; i < block; ++i) wrong += results[i] != expected[delivered * block + i];
                ++delivered;
            }
        }
        clock_gettime(CLOCK_MONOTONIC, &t1);
        const double seconds = (t1.tv_sec - t0.tv_sec) + (t1.tv_nsec - t0.tv_nsec) * 1e-9;
        std::snprintf(what, sizeof what, "the stream runs %u blocks of %u samples without an error (error %d)", pairs, block, static_cast<int>(stream.error()));
        check(streamed, what);
        check(delivered == Blocks && wrong == 0, "and every result block equals the registers' results");
        std::printf("      %u samples in %.2f ms: %.2f Msamples/s, %.0f us a block\n", total, seconds * 1e3, total / seconds * 1e-6, seconds / pairs * 1e6);
        if (!streamed) break;   // the DMA controller may need a reboot
    }

    // dsp::FftStream: blocks of frames through the streaming FFT, compared with the bins that the registers give for the same frames.
    if (dsp::hasStreamFft(bus)) {
        for (const unsigned frames : {1u, 3u}) {
            constexpr unsigned Blocks = 12, N = dsp::FftPoints;
            const unsigned pairs = Blocks + dsp::FftStream<UioBus>::Lag, block = frames * N, total = pairs * block;
            std::vector<std::int16_t> re(total, 0), im(total, 0), refRe(total), refIm(total), binRe(block), binIm(block);
            for (unsigned i = 0; i < Blocks * block; ++i) {
                x = x * 1664525u + 1013904223u;
                re[i] = static_cast<std::int16_t>(static_cast<int>((x >> 16) % 16001) - 8000);
                x = x * 1664525u + 1013904223u;
                im[i] = static_cast<std::int16_t>(static_cast<int>((x >> 16) % 16001) - 8000);
            }
            dsp::setOwner(bus, dsp::Owner::An5165);
            dsp::setOwner(bus, dsp::Owner::Linux);
            bool referenced = true;
            for (unsigned f = 0; referenced && f < pairs * frames; ++f)
                referenced = dsp::sfft::transform(bus, re.data() + f * N, im.data() + f * N, refRe.data() + f * N, refIm.data() + f * N, 1);
            char what[96];
            std::snprintf(what, sizeof what, "the registers give the bins of %u frames for the stream of %u frames a block", pairs * frames, frames);
            check(referenced, what);
            dsp::FftStream<UioBus> stream(bus, dma, buffer, DdrNonCached, frames);
            bool streamed = stream.begin();
            unsigned delivered = 0, wrong = 0;
            auto take = [&]() {
                const auto got = stream.collect(binRe.data(), binIm.data());
                if (got == dsp::FftStream<UioBus>::Result::Ok) {
                    for (unsigned i = 0; i < block; ++i) wrong += binRe[i] != refRe[delivered * block + i] || binIm[i] != refIm[delivered * block + i];
                    ++delivered;
                }
                return got != dsp::FftStream<UioBus>::Result::Failed;
            };
            timespec t0, t1;
            clock_gettime(CLOCK_MONOTONIC, &t0);
            for (unsigned b = 0; streamed && b < pairs; ++b) {
                streamed = stream.submit(re.data() + b * block, im.data() + b * block);
                if (streamed && b >= 1) streamed = take();
            }
            if (streamed) streamed = take();
            clock_gettime(CLOCK_MONOTONIC, &t1);
            const double seconds = (t1.tv_sec - t0.tv_sec) + (t1.tv_nsec - t0.tv_nsec) * 1e-9;
            std::snprintf(what, sizeof what, "the FFT stream runs %u blocks of %u frames without an error (error %d)", pairs, frames, static_cast<int>(stream.error()));
            check(streamed, what);
            check(delivered == Blocks && wrong == 0, "and every bin equals the registers' bin");
            std::printf("      %u samples in %.2f ms: %.2f Msamples/s, %.0f us a block\n", total, seconds * 1e3, total / seconds * 1e-6, seconds / pairs * 1e6);
            if (!streamed) break;
        }
    }

    dsp::setOwner(bus, dsp::Owner::An5165);
    std::printf("%d checks, %d failed\n", checks, failures);
    return failures == 0 ? 0 : 1;
}
