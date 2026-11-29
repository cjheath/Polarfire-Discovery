// stats_harness.cpp tests the counters of the FIR and the streaming FFT (Lib/rtl/dsp_stats.sv) in a Verilator model (stats_sim_top.sv): counts of samples, clipped samples,
// results and wrapped results, the peak, snapshots, windows and their flags, the streaming FFT's overflow count, and the errors that the registers report.
//
//   Vstats_sim_top       exit status 0 when every check passes

#include <algorithm>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <deque>
#include <string>
#include <vector>

#include "Vstats_sim_top.h"
#include "verilated.h"

#include "../../dsp.hpp"

namespace {

Vstats_sim_top *top;
unsigned long long now = 0;
int checks = 0, failures = 0;

void check(bool ok, const std::string &what)
{
    ++checks;
    if (!ok) ++failures;
    std::printf("%s  %s\n", ok ? "ok  " : "FAIL", what.c_str());
}

struct ApbOp {
    std::uint32_t addr = 0, wdata = 0, rdata = 0;
    bool write = false, err = false, done = false;
};

class ApbMaster {
public:
    std::deque<ApbOp *> queue;
    void drive()
    {
        if (state_ == Idle && !queue.empty()) {
            current_ = queue.front();
            queue.pop_front();
            state_ = Setup;
        }
        top->psel_i = state_ != Idle;
        top->penable_i = state_ == Access;
        if (current_) {
            top->paddr_i = current_->addr;
            top->pwrite_i = current_->write;
            top->pwdata_i = current_->wdata;
        }
    }
    void sample()
    {
        if (state_ == Setup) {
            state_ = Access;
        } else if (state_ == Access && top->pready_o) {
            current_->rdata = top->prdata_o;
            current_->err = top->pslverr_o;
            current_->done = true;
            state_ = Idle;
            current_ = nullptr;
        }
    }
private:
    enum State { Idle, Setup, Access } state_ = Idle;
    ApbOp *current_ = nullptr;
};

ApbMaster apb;

// The bus clock is a quarter of the cores' clock, and their edges never coincide.
void step()
{
    ++now;
    const bool pclk_edge = ((now + 3) % 20 == 0) && !top->pclk_i;
    if (pclk_edge) apb.sample();
    if ((now + 3) % 20 == 0) top->pclk_i ^= 1;
    if ((now + 2) % 5 == 0) top->clk_i ^= 1;
    top->eval();
    if (pclk_edge) { apb.drive(); top->eval(); }
}

std::uint32_t apb_access(std::uint32_t addr, bool write, std::uint32_t wdata, bool *err = nullptr)
{
    ApbOp op;
    op.addr = addr;
    op.write = write;
    op.wdata = wdata;
    apb.queue.push_back(&op);
    for (unsigned n = 0; !op.done; ++n) {
        if (n > 4000000) { std::printf("FAIL  no answer to the bus access at 0x%02x\n", addr); std::exit(2); }
        step();
    }
    if (err) *err = op.err;
    return op.rdata;
}

struct Bus {
    std::uint32_t read(std::uint32_t offset) { return apb_access(offset, false, 0); }
    void write(std::uint32_t offset, std::uint32_t value) { apb_access(offset, true, value); }
};
Bus bus;

constexpr std::uint32_t FirBase = dsp::reg::fir::Base, SfftBase = dsp::reg::sfft::Base;

std::uint32_t amplitude(std::int16_t x) { return static_cast<std::uint32_t>(x < 0 ? -static_cast<int>(x) : static_cast<int>(x)); }

// The FIR with only a centre tap: its results are the samples, delayed, times the tap over 2**14, wrapped to 16 bits.
bool freshFilter(std::int16_t centre)
{
    dsp::setOwner(bus, dsp::Owner::An5165);
    for (int i = 0; i < 100; ++i) step();
    dsp::setOwner(bus, dsp::Owner::Linux);
    for (int i = 0; i < 100; ++i) step();
    std::vector<std::int16_t> c(dsp::NumCoefficients, 0);
    c[63] = centre;
    return dsp::fir::loadCoefficients(bus, c.data());
}

std::int16_t ideal(std::int16_t centre, std::int16_t x) { return static_cast<std::int16_t>((static_cast<std::int64_t>(centre) * x) >> 14); }
bool wraps(std::int16_t centre, std::int16_t x)
{
    const std::int64_t v = (static_cast<std::int64_t>(centre) * x) >> 14;
    return v > 32767 || v < -32768;
}

// Samples of moderate amplitude with the given values put in at the given places.
std::vector<std::int16_t> make_samples(unsigned n, unsigned seed, int limit, const std::vector<std::pair<unsigned, std::int16_t>>& special)
{
    std::vector<std::int16_t> v;
    std::uint32_t x = 0x9e3779b9u + seed * 7919u;
    for (unsigned i = 0; i < n; ++i) {
        x = x * 1664525u + 1013904223u;
        v.push_back(static_cast<std::int16_t>(static_cast<int>((x >> 16) % (2 * limit + 1)) - limit));
    }
    for (auto &p : special) v[p.first] = p.second;
    return v;
}

void wait_cycles(int n) { for (int i = 0; i < n; ++i) step(); }

}  // namespace

int main(int argc, char **argv)
{
    Verilated::commandArgs(argc, argv);
    top = new Vstats_sim_top;
    top->clk_i = top->pclk_i = 0;
    top->slow_clk_i = 0;
    top->rst_ni = top->presetn_i = 0;
    top->psel_i = top->penable_i = top->pwrite_i = 0;
    for (int i = 0; i < 60; ++i) step();
    top->rst_ni = top->presetn_i = 1;
    wait_cycles(60);

    const std::int16_t Identity = 16384, Double = 32767;   // taps: 1.0 and 2.0
    check(dsp::present(bus), "the DSP block answers");

    // 1. The FIR's counts for a stream with clipped samples and results that wrap.
    {
        const unsigned n = 700;
        auto x = make_samples(n, 1, 9000, {{10, 32767}, {20, -32768}, {30, 29491}, {40, 29490}, {50, -29491}, {60, -29490}, {70, 20000}, {80, -17000}, {90, 16384}, {100, -16384}});
        x[300] = 25000;
        check(freshFilter(Double), "the filter loads a centre tap of 2.0");
        std::vector<std::int16_t> r(n - dsp::fir::Latency);
        check(dsp::fir::process(bus, x.data(), r.data(), n), "700 samples give 661 results");
        // Find the delay between a sample and its result, from the results.
        int delay = -1;
        for (int d = 0; d < 120 && delay < 0; ++d) {
            bool match = true;
            for (unsigned j = 0; match && j < r.size(); ++j) {
                const std::int16_t want = (static_cast<int>(j) >= d) ? ideal(Double, x[j - d]) : 0;
                match = r[j] == want;
            }
            if (match) delay = d;
        }
        check(delay >= 0, "the results are the samples times 2.0, delayed (the filter does what the test assumes)");
        std::printf("      the delay from a sample to its result is %d samples\n", delay);
        unsigned clipped = 0, wrapped = 0, peak = 0;
        for (unsigned i = 0; i < n; ++i) {
            clipped += amplitude(x[i]) >= 29491;
            peak = std::max(peak, amplitude(x[i]));
        }
        for (unsigned j = static_cast<unsigned>(delay); j < r.size(); ++j) wrapped += wraps(Double, x[j - delay]);
        const auto s = dsp::stats::take(bus, FirBase);
        std::printf("      samples %u, clipped %u (expected %u), results %u, wrapped %u (expected %u), peak %u\n", s.samples, s.clipped, clipped, s.outputs, s.faults, wrapped, s.peak);
        check(s.samples == n, "COUNT0 counts the 700 samples");
        check(s.clipped == clipped, "COUNT1 counts the samples of amplitude 29491 or more (and not 29490)");
        check(s.outputs == n - dsp::fir::Latency, "COUNT2 counts the 661 results");
        check(s.faults == wrapped && wrapped >= 5, "COUNT3 counts the results that wrap");
        check(s.peak == 32768, "PEAK is 32768 for a sample of -32768");
        check(s.sequence == 1, "the sequence counts one snapshot");
        const auto again = dsp::stats::readSnapshot(bus, FirBase);
        check(again.samples == n && again.sequence == 1, "reading the snapshot again gives the same counts");
        const auto cleared = dsp::stats::take(bus, FirBase);
        check(cleared.samples == 0 && cleared.clipped == 0 && cleared.outputs <= 0 + 0 && cleared.faults == 0 && cleared.peak == 0 && cleared.sequence == 2,
              "a snapshot clears the counts: the next one is empty (sequence 2)");
        check(!dsp::stats::saturated(bus, FirBase), "no count is saturated");
    }

    // 2. A different threshold.
    {
        check(freshFilter(Identity), "the filter loads a centre tap of 1.0");
        dsp::stats::write(bus, FirBase, dsp::stats::Threshold, 1000);
        check(dsp::stats::read(bus, FirBase, dsp::stats::Threshold) == 1000, "THRESHOLD reads back what you wrote");
        auto x = make_samples(200, 2, 4000, {{5, 999}, {6, -999}, {7, 1000}, {8, -1000}});
        dsp::fir::run(bus, true);
        dsp::fir::pushSamples(bus, x.data(), x.size());
        wait_cycles(4000);
        unsigned clipped = 0;
        for (auto v : x) clipped += amplitude(v) >= 1000;
        const auto s = dsp::stats::take(bus, FirBase);
        std::printf("      clipped %u (expected %u)\n", s.clipped, clipped);
        check(s.samples == 200 && s.clipped == clipped, "with a threshold of 1000, COUNT1 counts the samples of amplitude 1000 or more");
        dsp::fir::run(bus, false);
    }

    // 3. Windows: the flag is set for a window with too many clipped samples, and not for one with few.
    {
        check(freshFilter(Identity), "the filter loads again");
        dsp::stats::configure(bus, FirBase, 29491, 7, 10, 0xFFFFFFFFu);   // windows of 128 samples, at most 10 clipped
        check(dsp::stats::read(bus, FirBase, dsp::stats::WindowLog2) == 7 && dsp::stats::read(bus, FirBase, dsp::stats::Limit1) == 10, "the window and the limit read back");
        dsp::fir::run(bus, true);
        auto x = make_samples(256, 3, 4000, {});
        for (unsigned i = 0; i < 20; ++i) x[i * 5] = 30000;            // window 1: 20 clipped
        for (unsigned i = 0; i < 5; ++i) x[128 + i * 10] = -30000;      // window 2: 5 clipped
        dsp::fir::pushSamples(bus, x.data(), x.size());
        wait_cycles(4000);
        check((dsp::fir::irqStatus(bus) & dsp::irq::InputClipping) != 0, "INPUT_CLIPPING is set: window 1 had 20 clipped samples, the limit is 10");
        auto s = dsp::stats::readSnapshot(bus, FirBase);
        check(s.sequence == 2 && s.samples == 128 && s.clipped == 5, "the snapshot is window 2 (128 samples, 5 clipped), and the sequence says two windows");
        dsp::fir::clearIrqStatus(bus, dsp::irq::InputClipping);
        check((dsp::fir::irqStatus(bus) & dsp::irq::InputClipping) == 0, "INPUT_CLIPPING clears when you write 1 to it");
        auto y = make_samples(128, 4, 4000, {});
        for (unsigned i = 0; i < 10; ++i) y[i * 7] = 31000;             // exactly 10 clipped: not above the limit
        dsp::fir::pushSamples(bus, y.data(), y.size());
        wait_cycles(3000);
        check((dsp::fir::irqStatus(bus) & dsp::irq::InputClipping) == 0, "a window with exactly 10 clipped samples does not set it");
        auto z = make_samples(128, 5, 4000, {});
        for (unsigned i = 0; i < 11; ++i) z[i * 7] = -31000;            // 11 clipped
        dsp::fir::pushSamples(bus, z.data(), z.size());
        wait_cycles(3000);
        check((dsp::fir::irqStatus(bus) & dsp::irq::InputClipping) != 0, "a window with 11 clipped samples sets it");
        s = dsp::stats::readSnapshot(bus, FirBase);
        check(s.sequence == 4 && s.clipped == 11, "and the sequence counts four windows");
        // The flag can raise the interrupt.
        dsp::fir::enableInterrupts(bus, dsp::irq::InputClipping);
        wait_cycles(200);
        check((dsp::irqSummary(bus) & 1u) != 0, "with INPUT_CLIPPING enabled, the FIR's interrupt is raised");
        dsp::fir::enableInterrupts(bus, 0);
        dsp::fir::clearIrqStatus(bus, dsp::irq::InputClipping);
        dsp::fir::run(bus, false);
    }

    // 4. Errors from the registers.
    {
        bool err = false;
        apb_access(FirBase + dsp::stats::Index, true, 4, &err);
        check(!err, "STAT_INDEX takes 4");
        apb_access(FirBase + dsp::stats::Data, true, 1, &err);
        check(err, "a write to STAT_DATA while the index names the peak is an error");
        apb_access(FirBase + dsp::stats::Index, true, 12, &err);
        apb_access(FirBase + dsp::stats::Data, false, 0, &err);
        check(err, "a read of STAT_DATA while the index is 12 is an error");
        apb_access(FirBase + 0x3c, false, 0, &err);
        check(err, "word 15 is an error");
        apb_access(FirBase + dsp::stats::Index, true, 9, &err);
        apb_access(FirBase + dsp::stats::Data, true, 99, &err);
        check(!err && dsp::stats::read(bus, FirBase, dsp::stats::WindowLog2) == 30, "a window of 2**99 samples is held at 2**30");
    }

    // 5. A change of owner puts the defaults back.
    {
        dsp::setOwner(bus, dsp::Owner::An5165);
        wait_cycles(100);
        dsp::setOwner(bus, dsp::Owner::Linux);
        wait_cycles(100);
        check(dsp::stats::read(bus, FirBase, dsp::stats::Threshold) == 29491 && dsp::stats::read(bus, FirBase, dsp::stats::WindowLog2) == 0
              && dsp::stats::read(bus, FirBase, dsp::stats::Limit1) == 0xFFFFFFFFu && dsp::stats::read(bus, FirBase, dsp::stats::Sequence) == 0,
              "after a change of owner the threshold, the window, the limit and the sequence have their defaults");
    }

    // 6. The streaming FFT's counts, through the link: samples that the port gives the core, clipped samples, and the overflows that the core raises.
    {
        const unsigned m = 1000;
        const unsigned first = 40;   // results are numbered from 0; the sample for result j is x[j - delay]
        (void)first;
        // The delay of the filter, from a run of the identity filter.
        check(freshFilter(Identity), "the filter loads a centre tap of 1.0 for the link test");
        std::vector<std::int16_t> probe(200, 0);
        probe[0] = 5000;
        std::vector<std::int16_t> pr(probe.size() - dsp::fir::Latency);
        check(dsp::fir::process(bus, probe.data(), pr.data(), probe.size()), "an impulse goes through the filter");
        int delay = -1;
        for (unsigned j = 0; j < pr.size(); ++j) if (pr[j] == 5000) delay = static_cast<int>(j);
        std::printf("      the filter's delay is %d samples\n", delay);
        check(delay > 0, "the impulse comes out");
        auto place = [&](std::vector<std::int16_t> &x, unsigned result, std::int16_t v) { x[result - static_cast<unsigned>(delay)] = v; };

        // Without windows: exact counts.
        check(freshFilter(Identity), "the filter loads again for the counts");
        auto x = make_samples(m, 6, 5000, {});
        place(x, 100, 32767);      // the stand-in core flags a frame that has a sample with a real part of 0x7FFF: frame 0 has two, frame 1 has one, frame 2 none
        place(x, 200, 32767);
        place(x, 300, 32767);
        place(x, 150, 30000);      // clipped, no overflow
        place(x, 250, -30000);
        dsp::setLink(bus, true);
        dsp::sfft::run(bus, true, false);
        dsp::fir::run(bus, true);
        for (unsigned i = 0; i < m; i += 500) dsp::fir::pushSamples(bus, x.data() + i, 500);
        wait_cycles(20000);
        const auto s = dsp::stats::take(bus, SfftBase);
        std::printf("      samples %u, clipped %u, frames %u, frames with the flag %u, peak %u\n", s.samples, s.clipped, s.outputs, s.faults, s.peak);
        check(s.samples == 768, "COUNT0 counts the 768 samples of the three frames that the core took");
        check(s.clipped == 5, "COUNT1 counts the five clipped samples (three of 32767, two of 30000)");
        check(s.faults == 2, "COUNT3 counts the two frames in which the core held its overflow flag");
        check(s.peak == 32767, "PEAK is 32767");
        check(s.outputs == 3, "COUNT2 counts the three frames of bins");
        check((dsp::sfft::irqStatus(bus) & (dsp::irq::CoreOverflow)) != 0, "the sticky CORE_OVERFLOW flag is set as before");

        // With windows of one frame (256 samples): INPUT_CLIPPING is set for the window with four clipped samples (limit 2), and OVERFLOW_HIGH (limit 0) when a frame with the flag is counted.
        check(freshFilter(Identity), "the filter loads for the windows");
        dsp::stats::configure(bus, SfftBase, 29491, 8, 2, 0);
        dsp::setLink(bus, true);
        dsp::sfft::run(bus, true, false);
        dsp::fir::run(bus, true);
        for (unsigned i = 0; i < m; i += 500) dsp::fir::pushSamples(bus, x.data() + i, 500);
        wait_cycles(20000);
        check((dsp::sfft::irqStatus(bus) & dsp::irq::SfftInputClipping) != 0, "INPUT_CLIPPING is set: window 1 had four clipped samples and the limit is 2");
        check((dsp::sfft::irqStatus(bus) & dsp::irq::SfftOverflowHigh) != 0, "OVERFLOW_HIGH is set: a window counted a frame in which the core held its flag");
        const auto w = dsp::stats::readSnapshot(bus, SfftBase);
        check(w.sequence == 3 && w.samples == 256, "three windows of 256 samples are done");
        dsp::sfft::clearIrqStatus(bus, dsp::irq::SfftOverflowHigh | dsp::irq::SfftInputClipping);
        check((dsp::sfft::irqStatus(bus) & (dsp::irq::SfftOverflowHigh | dsp::irq::SfftInputClipping)) == 0, "both clear when you write 1 to them");
        dsp::sfft::run(bus, false);
        dsp::setLink(bus, false);
    }

    std::printf("%d checks, %d failed\n", checks, failures);
    delete top;
    return failures ? 1 : 0;
}
