// dsp_tests.hpp: tests of the DSP port, written for any bus (see dsp.hpp). The board program (dsp_test.cpp) and the simulation harness
// (sim/dsp_harness.cpp) run the same code, so the tests that pass on the HDL are the ones to run on the board.
//
// The tests that compare results need a file of vectors, which tools/export_vectors.py writes. They skip without one.

#pragma once

#include <algorithm>
#include <cmath>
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

// The results before this one depend on what went through the filter earlier: 127 taps, and the demo's delay of 47 results.
constexpr std::size_t FirSettled = 173;

// The largest difference, in counts, between bins and the transform of the frames divided by StreamScale (a direct sum, which is slow and
// does not depend on any FFT code). It checks the streaming FFT, whose bins differ from the exact ones by the rounding of the core.
inline double streamError(const std::vector<std::int16_t>& re, const std::vector<std::int16_t>& im, const std::vector<std::int16_t>& binRe,
                          const std::vector<std::int16_t>& binIm, std::size_t frames, bool inverse)
{
    const double pi = std::acos(-1.0);
    double worst = 0;
    for (std::size_t f = 0; f < frames; ++f) {
        for (std::size_t k = 0; k < FftPoints; ++k) {
            double sr = 0, si = 0;
            for (std::size_t n = 0; n < FftPoints; ++n) {
                const double angle = (inverse ? 2.0 : -2.0) * pi * static_cast<double>((k * n) % FftPoints) / FftPoints;
                const double c = std::cos(angle), s = std::sin(angle);
                const double xr = re[f * FftPoints + n], xi = im[f * FftPoints + n];
                sr += xr * c - xi * s;
                si += xr * s + xi * c;
            }
            const double er = std::fabs(binRe[f * FftPoints + k] - sr / sfft::StreamScale);
            const double ei = std::fabs(binIm[f * FftPoints + k] - si / sfft::StreamScale);
            if (er > worst) worst = er;
            if (ei > worst) worst = ei;
        }
    }
    return worst;
}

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
            for (std::size_t k = FirSettled; done && k < c.samples.size() - fir::Latency; ++k)
                if (got[k] != c.expected[k]) ++wrong;
            if (done && wrong == 0) ++firPassed;
            else std::printf("      FIR case %u: %zu results differ from the expected ones%s\n", firCases - 1, wrong, done ? "" : " (the stream stalled)");
        }
        check(firCases > 0 && firPassed == firCases, "every FIR case matches the convolution from result 173 on");
        std::printf("      %u FIR cases\n", firCases);
        check((fir::irqStatus(bus) & (irq::SampleOverrun | irq::ResultUnderflow | irq::CoefError)) == 0, "the FIR streams raised no error flag");

        // The results do not depend on when the samples arrive: one sample at a time, with bus accesses between the samples.
        if (!vectors.fir.empty()) {
            const FirCase& c = vectors.fir[0];
            const std::size_t valid = c.samples.size() - fir::Latency;
            std::vector<std::int16_t> got(valid);
            fir::flush(bus);
            const bool loaded = fir::loadCoefficients(bus, c.coefficients.data());
            fir::run(bus, true);
            std::size_t pulled = 0;
            for (std::size_t i = 0; loaded && i < c.samples.size(); ++i) {
                fir::pushSamples(bus, c.samples.data() + i, 1);
                for (int pause = 0; pause < 3; ++pause) (void)fir::status(bus);
                pulled += fir::pullResults(bus, got.data() + pulled, valid - pulled);
            }
            for (unsigned idle = 0; pulled < valid && idle < 100000; ++idle) pulled += fir::pullResults(bus, got.data() + pulled, valid - pulled);
            std::size_t wrong = 0;
            for (std::size_t k = FirSettled; pulled == valid && k < valid; ++k)
                if (got[k] != c.expected[k]) ++wrong;
            check(loaded && pulled == valid && wrong == 0, "the FIR's results are the same when the samples arrive one at a time");
            fir::run(bus, false);
            fir::flush(bus);
        }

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
        const std::uint32_t compute = fftComputeClocks(bus);
        std::printf("      the FFT took %u clock cycles for the last frame\n", compute);
        check(compute >= 900 && compute <= 1300, "FFT_COMPUTE is between 900 and 1300 cycles");
        check(uptime(bus) != uptime(bus), "UPTIME counts");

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

    // The streaming FFT, when the design has it: its bins match the transform, gapless frames included.
    if (hasStreamFft(bus)) {
        constexpr std::size_t StreamFrames = 3;
        constexpr double Tolerance = 6.0;
        setOwner(bus, Owner::Linux);
        sfft::flush(bus);
        std::uint32_t seed = 12345;
        auto next = [&seed]() { seed = seed * 1664525u + 1013904223u; return static_cast<std::int16_t>(static_cast<std::int32_t>(seed >> 16) % 16000 - 8000); };
        std::vector<std::int16_t> re(StreamFrames * FftPoints), im(StreamFrames * FftPoints), binRe(re.size()), binIm(re.size());
        for (std::size_t i = 0; i < re.size(); ++i) { re[i] = next(); im[i] = next(); }

        // Frames queued before RUN go in one after the other.
        sfft::run(bus, false);
        const bool queued = sfft::pushSamples(bus, re.data(), im.data(), re.size()) == re.size();
        sfft::run(bus, true);
        std::size_t got = 0;
        for (unsigned idle = 0; queued && got < re.size() && idle < 1000000; ++idle)
            got += sfft::pullBins(bus, binRe.data() + got, binIm.data() + got, re.size() - got);
        check(queued && got == re.size(), "the streaming FFT puts out the bins of three frames");
        const double error = streamError(re, im, binRe, binIm, StreamFrames, false);
        std::printf("      the largest difference from the transform is %.1f counts\n", error);
        check(error <= Tolerance, "the streaming FFT's bins match the transform");
        check(sfft::frames(bus) == StreamFrames, "the streaming FFT counts three frames");
        check(sfft::inFlight(bus) == 0, "no frame is left in the core");
        check((sfft::irqStatus(bus) & irq::SampleOverrun) == 0 && (sfft::irqStatus(bus) & (1u << 6)) == 0, "the streaming FFT raised no error flag");

        // One inverse frame.
        sfft::flush(bus);
        std::vector<std::int16_t> oneRe(re.begin(), re.begin() + FftPoints), oneIm(im.begin(), im.begin() + FftPoints);
        std::vector<std::int16_t> outRe(FftPoints), outIm(FftPoints);
        const bool inverseDone = sfft::transform(bus, oneRe.data(), oneIm.data(), outRe.data(), outIm.data(), 1, true);
        check(inverseDone && streamError(oneRe, oneIm, outRe, outIm, 1, true) <= Tolerance, "the streaming FFT's inverse transform matches");

        // A flush in the middle of a frame leaves nothing behind.
        sfft::run(bus, false);
        sfft::flush(bus);
        sfft::pushSamples(bus, re.data(), im.data(), FftPoints + 44);
        sfft::run(bus, true);
        sfft::flush(bus);
        for (int i = 0; i < 400; ++i) (void)sfft::status(bus);
        check(sfft::outLevel(bus) == 0 && sfft::inFlight(bus) == 0, "a flush in the middle of a frame leaves no bins and no frame in the core");
        std::vector<std::int16_t> twoRe(re.begin() + FftPoints, re.end()), twoIm(im.begin() + FftPoints, im.end());
        std::vector<std::int16_t> twoOutRe(twoRe.size()), twoOutIm(twoRe.size());
        const bool afterFlush = sfft::transform(bus, twoRe.data(), twoIm.data(), twoOutRe.data(), twoOutIm.data(), 2);
        check(afterFlush && streamError(twoRe, twoIm, twoOutRe, twoOutIm, 2, false) <= Tolerance, "the streaming FFT works after the flush");
        sfft::run(bus, false);
    }

    // The FIR stops, and loses nothing, when its results are not read. A coefficient load starts the count of the first Latency samples again.
    {
        const std::int16_t noCoefficients[NumCoefficients] = {};
        fir::flush(bus);
        (void)fir::loadCoefficients(bus, noCoefficients);
        std::vector<std::int16_t> ramp(depth);
        for (std::size_t i = 0; i < ramp.size(); ++i) ramp[i] = static_cast<std::int16_t>(i);
        fir::run(bus, true);
        const std::size_t queued = fir::pushSamples(bus, ramp.data(), ramp.size());
        for (int i = 0; i < 200; ++i) (void)fir::status(bus);
        check(queued == depth, "a whole FIFO of samples queues");
        check(fir::inLevel(bus) == 0 && fir::outLevel(bus) == depth - fir::Latency, "a whole FIFO of samples gives that many results less the latency");
        const std::size_t more = fir::pushSamples(bus, ramp.data(), 100);
        for (int i = 0; i < 200; ++i) (void)fir::status(bus);
        const std::uint32_t in = fir::inLevel(bus), out = fir::outLevel(bus);
        check(more == 100 && in > 0 && in + out + fir::Latency == depth + 100 && out >= depth - 16 && out <= depth - 6,
              "the FIR stops when the result FIFO is nearly full, and no sample is lost");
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
        const std::int16_t noCoefficients[NumCoefficients] = {};
        fir::flush(bus);
        (void)fir::loadCoefficients(bus, noCoefficients);
        fir::setOutWatermark(bus, 4);
        fir::enableInterrupts(bus, irq::OutWatermark);
        check((irqSummary(bus) & 1u) == 0, "the FIR's interrupt is quiet with no results");
        std::int16_t samples[6 + fir::Latency] = {};
        for (std::size_t i = 0; i < 6 + fir::Latency; ++i) samples[i] = static_cast<std::int16_t>(10 * (i + 1));
        std::int16_t got[6];
        fir::run(bus, true);
        fir::pushSamples(bus, samples, 6 + fir::Latency);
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

// The counters' tests, for a design that has them (hasStats): the FIR's counts of samples, clipped samples, results and wraps against what the test knows, the peak, the snapshot, a window that sets
// its flag, and the defaults that a change of owner puts back. The test skips on a design without counters.
template <class Bus> int runStatsTests(Bus& bus)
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
    if (!hasStats(bus)) {
        std::printf("skip  the design has no counters\n");
        return 0;
    }
    constexpr std::uint32_t base = reg::fir::Base;
    auto amplitude = [](std::int16_t v) { return static_cast<unsigned>(v < 0 ? -static_cast<int>(v) : static_cast<int>(v)); };
    std::int16_t coefficients[NumCoefficients] = {};
    coefficients[63] = 16384;                      // a centre tap of 1.0: no result wraps
    auto freshFilter = [&]() {
        setOwner(bus, Owner::An5165);
        setOwner(bus, Owner::Linux);
        return fir::loadCoefficients(bus, coefficients);
    };
    auto samples = [](unsigned n, std::uint32_t seed) {
        std::vector<std::int16_t> v(n);
        std::uint32_t x = seed;
        for (auto &s : v) {
            x = x * 1664525u + 1013904223u;
            s = static_cast<std::int16_t>(static_cast<int>((x >> 16) % 8001) - 4000);
        }
        return v;
    };

    check(freshFilter(), "the filter loads a centre tap of 1.0");
    auto x = samples(200, 11);
    x[10] = 30000;
    x[20] = -32768;
    x[30] = 29490;       // below the default threshold of 29491
    x[40] = -29491;      // at it
    unsigned clipped = 0, peak = 0;
    for (auto v : x) {
        clipped += amplitude(v) >= 29491;
        peak = std::max(peak, amplitude(v));
    }
    std::vector<std::int16_t> results(200 - fir::Latency);
    check(fir::process(bus, x.data(), results.data(), 200), "200 samples give 161 results");
    auto s = stats::take(bus, base);
    check(s.samples == 200, "COUNT0 counts the 200 samples");
    check(s.clipped == clipped && clipped == 3, "COUNT1 counts the three samples of amplitude 29491 or more");
    check(s.outputs == 200 - fir::Latency, "COUNT2 counts the 161 results");
    check(s.faults == 0, "COUNT3 counts no wrapped result for a gain of 1.0");
    check(s.peak == peak && peak == 32768, "PEAK is 32768");
    check(stats::take(bus, base).samples == 0, "a snapshot clears the counts");

    // A window of 64 samples, at most 4 clipped.
    stats::configure(bus, base, 29491, 6, 4, 0xFFFFFFFFu);
    fir::clearIrqStatus(bus, irq::InputClipping);
    auto a = samples(64, 12);
    for (unsigned i = 0; i < 5; ++i) a[i * 9] = 31000;
    fir::pushSamples(bus, a.data(), a.size());
    for (unsigned spin = 0; spin < 100000 && (fir::irqStatus(bus) & irq::InputClipping) == 0; ++spin) {}
    check((fir::irqStatus(bus) & irq::InputClipping) != 0, "a window of 64 samples with 5 clipped (the limit is 4) sets INPUT_CLIPPING");
    fir::clearIrqStatus(bus, irq::InputClipping);
    auto b = samples(64, 13);
    for (unsigned i = 0; i < 4; ++i) b[i * 9] = -31000;
    fir::pushSamples(bus, b.data(), b.size());
    for (unsigned spin = 0; spin < 100000 && fir::inLevel(bus) != 0; ++spin) {}
    for (int i = 0; i < 2000; ++i) (void)fir::status(bus);
    check((fir::irqStatus(bus) & irq::InputClipping) == 0, "a window with 4 clipped does not");
    fir::run(bus, false);
    fir::flush(bus);

    setOwner(bus, Owner::An5165);
    setOwner(bus, Owner::Linux);
    check(stats::read(bus, base, stats::Threshold) == 29491 && stats::read(bus, base, stats::WindowLog2) == 0 && stats::read(bus, base, stats::Sequence) == 0,
          "a change of owner puts the defaults back");
    setOwner(bus, Owner::An5165);
    std::printf("%d counter checks, %d failed\n", checks, failures);
    return failures;
}

// The DMA window's tests, for a design that has it (hasDmaPort), run by the CPU through the window's address range instead of the DMA controller. A window is any type
// with std::uint32_t read(std::uint32_t offset) and void write(std::uint32_t offset, std::uint32_t value), where the offset counts bytes from the
// window's base (the FIR at 0, the streaming FFT at 0x1000). The same samples must give the same results through the window and through the registers, the FIR's
// results must reach the streaming FFT's sample FIFO while the link is on, and the window must raise no error flag.
constexpr std::uint32_t FirWindowOffset  = 0x0000;
constexpr std::uint32_t SfftWindowOffset = 0x1000;

template <class Bus, class Window> int runWindowTests(Bus& bus, Window& window)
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

    check(present(bus) && hasDmaPort(bus), "the DMA window is present");
    const unsigned n = 300, results = n - fir::Latency;
    std::int16_t samples[n], coefficients[NumCoefficients], reference[results], got[results];
    std::uint32_t x = 0x2468ace;
    for (unsigned i = 0; i < n; ++i) {
        x = x * 1664525u + 1013904223u;
        samples[i] = static_cast<std::int16_t>(static_cast<int>((x >> 16) % 16001) - 8000);
    }
    for (unsigned i = 0; i < NumCoefficients; ++i) coefficients[i] = static_cast<std::int16_t>(static_cast<int>(i * 53) % 401 - 200);

    // A change of owner and back resets the cores and the ports, and the filter gets its coefficients again.
    auto freshFilter = [&]() {
        setOwner(bus, Owner::An5165);
        setOwner(bus, Owner::Linux);
        return fir::loadCoefficients(bus, coefficients);
    };

    check(freshFilter() && fir::process(bus, samples, reference, n), "the registers give the filter's results for 300 samples");
    check(freshFilter(), "the coefficients load again after a reset");
    fir::run(bus, true);
    for (unsigned i = 0; i < n; ++i) window.write(FirWindowOffset, static_cast<std::uint16_t>(samples[i]));
    for (unsigned spin = 0; spin < 100000 && fir::outLevel(bus) < results; ++spin) {}
    check(fir::outLevel(bus) == results, "300 samples written to the FIR window give 261 results");
    unsigned wrong = 0;
    for (unsigned i = 0; i < results; ++i) got[i] = static_cast<std::int16_t>(window.read(FirWindowOffset));
    for (unsigned i = 0; i < results; ++i) wrong += got[i] != reference[i];
    check(wrong == 0, "and the results read from the FIR window are the register path's results");
    check(fir::outLevel(bus) == 0, "reading the window took every result");
    check(!dmaPortError(bus) && (fir::irqStatus(bus) & (irq::SampleOverrun | irq::ResultUnderflow)) == 0, "the window flagged no error");

    // An empty FIR returns 0 and sets RESULT_UNDERFLOW, as the register does.
    check(window.read(FirWindowOffset) == 0 && (fir::irqStatus(bus) & irq::ResultUnderflow) != 0, "reading an empty FIR window returns 0 and sets RESULT_UNDERFLOW");
    fir::clearIrqStatus(bus, irq::Sticky);

    // The link.
    if (hasStreamFft(bus)) {
        check(freshFilter(), "the coefficients load before the link test");
        setLink(bus, true);
        check(link(bus), "the link turns on");
        fir::run(bus, true);
        for (unsigned i = 0; i < n; ++i) window.write(FirWindowOffset, static_cast<std::uint16_t>(samples[i]));
        for (unsigned spin = 0; spin < 100000 && sfft::inLevel(bus) < results; ++spin) {}
        check(sfft::inLevel(bus) == results && fir::outLevel(bus) == 0, "with the link on, the FIR's 261 results wait in the streaming FFT's sample FIFO");
        check((sfft::irqStatus(bus) & irq::SampleOverrun) == 0, "and the streaming FFT flagged no overrun");
        setLink(bus, false);
        check(!link(bus), "the link turns off");
        setOwner(bus, Owner::An5165);
        setOwner(bus, Owner::Linux);
        check(sfft::inLevel(bus) == 0, "a change of owner empties the streaming FFT's sample FIFO");
    }

    setOwner(bus, Owner::An5165);
    std::printf("%d window checks, %d failed\n", checks, failures);
    return failures;
}

}  // namespace dsp
