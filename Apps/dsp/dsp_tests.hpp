// dsp_tests.hpp: tests of the DSP port, written for any bus (see dsp.hpp). The board program (dsp_test.cpp) and the simulation harness
// (sim/dsp_harness.cpp) run the same code, so the tests that pass on the HDL are the ones to run on the board.
//
// The tests that compare results need a file of vectors, which tools/export_vectors.py writes. They skip without one.

#pragma once

#include <cstdint>
#include <cstdio>
#include <fstream>
#include <string>
#include <vector>

#include "dsp.hpp"

namespace dsp {

struct TestOptions {
    std::string vectorFile;        // the file of vectors; empty skips the tests that need it
    unsigned maxFftVectors = 0;    // 0 runs every FFT vector in the file
    unsigned maxFirCases   = 0;    // 0 runs every FIR case
};

// The results before this one depend on what went through the filter earlier: 127 taps and a delay of 46 samples.
constexpr std::size_t FirSettled = 173;

struct FftVector {
    std::vector<std::int16_t> window, re, im;
};

struct FirCase {
    std::vector<std::int16_t> coefficients, samples, expected;
};

struct Vectors {
    std::vector<FftVector> fft;
    std::vector<FirCase> fir;
};

// The file holds "DSPV", a version, the FFT vector count and the FIR case count, as 32-bit little-endian numbers, then each FFT vector as
// 256 window samples, 256 real bins and 256 imaginary bins, and each FIR case as a sample count n, 64 coefficients, n samples and n results,
// all 16-bit little-endian.
inline bool loadVectors(const std::string& path, Vectors& out)
{
    std::ifstream file(path, std::ios::binary);
    if (!file) return false;
    auto u32 = [&]() { std::uint32_t v = 0; file.read(reinterpret_cast<char *>(&v), 4); return v; };
    auto i16s = [&](std::vector<std::int16_t>& v, std::size_t n) {
        v.resize(n);
        file.read(reinterpret_cast<char *>(v.data()), static_cast<std::streamsize>(2 * n));
    };
    char magic[4] = {};
    file.read(magic, 4);
    if (!file || magic[0] != 'D' || magic[1] != 'S' || magic[2] != 'P' || magic[3] != 'V') return false;
    if (u32() != 1) return false;
    const std::uint32_t fftCount = u32(), firCount = u32();
    out.fft.resize(fftCount);
    for (auto& v : out.fft) { i16s(v.window, FftPoints); i16s(v.re, FftPoints); i16s(v.im, FftPoints); }
    out.fir.resize(firCount);
    for (auto& c : out.fir) {
        const std::uint32_t n = u32();
        i16s(c.coefficients, NumCoefficients);
        i16s(c.samples, n);
        i16s(c.expected, n);
    }
    return static_cast<bool>(file);
}

// Returns the number of checks that failed.
template <class Bus> int runTests(Bus& bus, const TestOptions& options)
{
    int failures = 0;
    int checks = 0;

    auto check = [&](bool condition, const char *what) {
        ++checks;
        if (!condition) {
            ++failures;
            std::printf("FAIL  %s\n", what);
        } else {
            std::printf("ok    %s\n", what);
        }
    };

    // Identity.
    check(present(bus), "the ID register reads DSP1");
    const std::uint32_t hz = clockHz(bus);
    std::printf("      version %u.%u, core clock %u Hz, FIFOs of %u words\n", version(bus) >> 16, version(bus) & 0xffffu, hz, fifoDepth(bus));
    check(hz > 1000000u && hz < 1000000000u, "CLOCK_HZ is between 1 MHz and 1 GHz");
    const std::uint32_t depth = fifoDepth(bus);
    check(depth >= 512 && (depth & (depth - 1)) == 0, "the FIFOs hold a power of two words, at least 512");
    check(bus.read(reg::Caps) == ((256u << 16) | 127u), "CAPS says 127 taps and 256 points");

    // Ownership.
    setOwner(bus, Owner::Linux);
    check(owner(bus) == Owner::Linux, "software takes the cores");
    setOwner(bus, Owner::An5165);
    check(owner(bus) == Owner::An5165, "the demo's logic gets them back");

    // While the demo owns the cores, nothing that software queues reaches them.
    {
        const std::int16_t samples[8] = {1, 2, 3, 4, 5, 6, 7, 8};
        fir::flush(bus);
        fir::run(bus, true);
        fir::pushSamples(bus, samples, 8);
        for (int i = 0; i < 50; ++i) (void)fir::status(bus);
        check(fir::inLevel(bus) == 8 && fir::outLevel(bus) == 0, "samples wait while the demo owns the cores");
        check((fir::status(bus) & status::Running) == 0, "RUNNING stays clear while the demo owns the cores");
        fir::flush(bus);
        fir::run(bus, false);
    }

    setOwner(bus, Owner::Linux);

    // FIR: the coefficient load refuses a wrong count and accepts 64.
    {
        fir::flush(bus);
        for (int i = 0; i < 63; ++i) bus.write(reg::fir::Coef, 0);
        bus.write(reg::fir::Control, control::Apply);
        check((fir::irqStatus(bus) & irq::CoefError) != 0, "applying 63 coefficients is an error");
        fir::flush(bus);
        check(fir::irqStatus(bus) == (irq::InLow), "FLUSH clears the flags");
        std::int16_t c[NumCoefficients] = {};
        c[0] = 100;
        check(fir::loadCoefficients(bus, c), "loading 64 coefficients works");
    }

    // FIR against the vectors.
    Vectors vectors;
    const bool haveVectors = !options.vectorFile.empty() && loadVectors(options.vectorFile, vectors);
    if (!haveVectors) {
        std::printf("skip  no vector file (%s): the FIR and FFT result tests do not run\n", options.vectorFile.empty() ? "none named" : "cannot read it");
    } else {
        unsigned firCases = 0, firPassed = 0;
        for (const FirCase& c : vectors.fir) {
            if (options.maxFirCases && firCases >= options.maxFirCases) break;
            ++firCases;
            fir::flush(bus);
            std::vector<std::int16_t> got(c.samples.size());
            const bool loaded = fir::loadCoefficients(bus, c.coefficients.data());
            const bool done = loaded && fir::process(bus, c.samples.data(), got.data(), c.samples.size());
            std::size_t wrong = 0;
            for (std::size_t k = FirSettled; done && k < got.size(); ++k)
                if (got[k] != c.expected[k]) ++wrong;
            if (done && wrong == 0) ++firPassed;
            else std::printf("      FIR case %u: %zu results differ from the expected ones%s\n", firCases - 1, wrong, done ? "" : " (the stream stalled)");
        }
        check(firCases > 0 && firPassed == firCases, "every FIR case matches from result 173 on");
        std::printf("      %u FIR cases\n", firCases);
        check((fir::irqStatus(bus) & (irq::SampleOverrun | irq::ResultUnderflow | irq::CoefError)) == 0, "the FIR streams raised no error flag");

        unsigned fftCount = 0, fftPassed = 0;
        std::vector<std::int16_t> re(FftPoints), im(FftPoints);
        fft::flush(bus);
        for (const FftVector& v : vectors.fft) {
            if (options.maxFftVectors && fftCount >= options.maxFftVectors) break;
            ++fftCount;
            const bool done = fft::transform(bus, v.window.data(), re.data(), im.data());
            if (done && re == v.re && im == v.im) ++fftPassed;
            else std::printf("      FFT vector %u differs%s\n", fftCount - 1, done ? "" : " (no bins arrived)");
        }
        check(fftCount > 0 && fftPassed == fftCount, "every FFT vector gives the expected bins");
        std::printf("      %u FFT vectors\n", fftCount);
        check(fft::frames(bus) == fftCount, "FRAMES counts the frames");
        check(fft::outLevel(bus) == 0, "no bin is left over");

        // Three frames queued at once come out as three frames, in order.
        if (vectors.fft.size() >= 3) {
            fft::flush(bus);
            fft::run(bus, true);
            std::vector<std::int16_t> all, binRe(3 * FftPoints), binIm(3 * FftPoints);
            for (int f = 0; f < 3; ++f) all.insert(all.end(), vectors.fft[f].window.begin(), vectors.fft[f].window.end());
            bool queued = fft::pushSamples(bus, all.data(), nullptr, all.size()) == all.size();
            std::size_t got = 0;
            for (unsigned idle = 0; queued && got < 3 * FftPoints && idle < 1000000; ++idle)
                got += fft::pullBins(bus, binRe.data() + got, binIm.data() + got, 3 * FftPoints - got);
            bool same = queued && got == 3 * FftPoints;
            for (int f = 0; same && f < 3; ++f)
                for (std::size_t i = 0; i < FftPoints; ++i)
                    if (binRe[f * FftPoints + i] != vectors.fft[f].re[i] || binIm[f * FftPoints + i] != vectors.fft[f].im[i]) same = false;
            check(same, "three frames queued together come out in order");
            check(fft::frames(bus) == 3, "FRAMES counts three");
            check((fft::irqStatus(bus) & irq::FrameDone) != 0, "FRAME_DONE is set");
            fft::clearIrqStatus(bus, irq::FrameDone);
            check((fft::irqStatus(bus) & irq::FrameDone) == 0, "FRAME_DONE clears when written with 1");
        }
    }

    // The FIR stops, and loses nothing, when its results are not read.
    {
        fir::flush(bus);
        std::vector<std::int16_t> ramp(depth);
        for (std::size_t i = 0; i < ramp.size(); ++i) ramp[i] = static_cast<std::int16_t>(i);
        fir::run(bus, true);
        const std::size_t queued = fir::pushSamples(bus, ramp.data(), ramp.size());
        for (int i = 0; i < 200; ++i) (void)fir::status(bus);
        const std::uint32_t in = fir::inLevel(bus), out = fir::outLevel(bus);
        check(queued == depth, "a whole FIFO of samples queues");
        check(in + out == depth && out >= depth - 4 && out <= depth && in <= 4, "the FIR stops when the result FIFO is nearly full, and no sample is lost");
        check((fir::irqStatus(bus) & irq::SampleOverrun) == 0, "no overrun flag from a full stream");
        fir::run(bus, false);
        fir::flush(bus);
    }

    // Flags: a sample into a full FIFO, and a result from an empty one.
    {
        fir::flush(bus);
        fir::run(bus, false);
        for (std::uint32_t i = 0; i <= depth; ++i) bus.write(reg::fir::Sample, i);
        check((fir::irqStatus(bus) & irq::SampleOverrun) != 0, "a sample into a full FIFO sets SAMPLE_OVERRUN");
        check(fir::inLevel(bus) == depth, "the FIFO still holds a full FIFO of samples");
        fir::flush(bus);
        check(bus.read(reg::fir::Result) == 0, "a result read from an empty FIFO gives 0");
        check((fir::irqStatus(bus) & irq::ResultUnderflow) != 0, "and sets RESULT_UNDERFLOW");
        fir::flush(bus);

        fft::flush(bus);
        fft::run(bus, false);
        for (std::uint32_t i = 0; i <= depth; ++i) bus.write(reg::fft::Sample, i);
        check((fft::irqStatus(bus) & irq::SampleOverrun) != 0, "FFT: a sample into a full FIFO sets SAMPLE_OVERRUN");
        fft::flush(bus);
        check(bus.read(reg::fft::Result) == 0 && (fft::irqStatus(bus) & irq::ResultUnderflow) != 0, "FFT: a result read from an empty FIFO gives 0 and sets RESULT_UNDERFLOW");
        fft::flush(bus);
    }

    // The interrupt summary follows the watermark of the FIR's results.
    {
        fir::flush(bus);
        fir::setOutWatermark(bus, 4);
        fir::enableInterrupts(bus, irq::OutWatermark);
        check((irqSummary(bus) & 1u) == 0, "the FIR's interrupt is quiet with no results");
        const std::int16_t samples[6] = {10, 20, 30, 40, 50, 60};
        std::int16_t got[6];
        fir::run(bus, true);
        fir::pushSamples(bus, samples, 6);
        for (int i = 0; i < 100; ++i) (void)fir::status(bus);
        check((irqSummary(bus) & 1u) != 0, "the FIR's interrupt rises at the watermark");
        fir::pullResults(bus, got, 6);
        check((irqSummary(bus) & 1u) == 0, "and falls when the results are read");
        fir::enableInterrupts(bus, 0);
        fir::run(bus, false);
        fir::flush(bus);
        fir::setOutWatermark(bus, 1);
    }

    // Give the cores back to the demo's logic.
    setOwner(bus, Owner::An5165);
    check(owner(bus) == Owner::An5165, "the cores go back to the demo's logic");

    std::printf("%d checks, %d failed\n", checks, failures);
    return failures;
}

}  // namespace dsp
