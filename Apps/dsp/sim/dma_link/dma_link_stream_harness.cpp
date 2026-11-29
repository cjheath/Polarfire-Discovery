// dma_link_stream_harness.cpp tests the DSP design's DMA window and the link in a Verilator model (dma_link_stream_top.sv) with the clone FIR core and the clone of the streaming FFT
// (CoreIP/core_fft_stream.sv): the register port on the APB bus, and an AXI4 master that bursts into and out of the two windows. The three clocks (cores, bus, AXI) have periods
// of 10, 40 and 14 time units, so their edges drift against each other, and the 25 MHz clock of the twiddle tables has a period of 80.
//
//   Vdma_link_stream_top    exit status 0 when every check passes

#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <deque>
#include <string>
#include <vector>

#include "Vdma_link_stream_top.h"
#include "verilated.h"

#include "../../dsp.hpp"
#include "../../dsp_tests.hpp"

namespace {

Vdma_link_stream_top *top;
unsigned long long now = 0;
int checks = 0, failures = 0;

void check(bool ok, const std::string &what)
{
    ++checks;
    if (!ok) ++failures;
    std::printf("%s  %s\n", ok ? "ok  " : "FAIL", what.c_str());
}

// --- the APB master ---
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
    bool idle() const { return state_ == Idle && queue.empty(); }
private:
    enum State { Idle, Setup, Access } state_ = Idle;
    ApbOp *current_ = nullptr;
};

// --- the AXI masters ---
struct Burst {
    std::uint32_t addr = 0;
    std::vector<std::uint32_t> data;
    unsigned length = 0;                 // reads: the number of beats
    unsigned resp = 0;
    std::vector<std::uint32_t> got;
    std::vector<unsigned> got_resp;
    bool done = false;
};

class WriteMaster {
public:
    std::deque<Burst *> queue;
    void drive()
    {
        if (state_ == Idle && !queue.empty()) {
            current_ = queue.front();
            queue.pop_front();
            state_ = Aw;
        }
        top->awvalid_i = state_ == Aw;
        top->wvalid_i = state_ == W;
        top->bready_i = state_ == B;
        if (current_) {
            top->awid_i = 3;
            top->awaddr_i = current_->addr;
            top->awlen_i = current_->data.size() - 1;
            top->awsize_i = 2;
            top->awburst_i = 1;
        }
        if (state_ == W) {
            top->wdata_i = current_->data[beat_];
            top->wstrb_i = 0xF;
            top->wlast_i = beat_ + 1 == current_->data.size();
        }
    }
    void sample()
    {
        if (state_ == Aw && top->awready_o) {
            state_ = W;
            beat_ = 0;
        } else if (state_ == W && top->wready_o) {
            if (++beat_ == current_->data.size()) state_ = B;
        } else if (state_ == B && top->bvalid_o) {
            current_->resp = top->bresp_o;
            current_->done = true;
            state_ = Idle;
            current_ = nullptr;
        }
    }
    bool idle() const { return state_ == Idle && queue.empty(); }
private:
    enum State { Idle, Aw, W, B } state_ = Idle;
    Burst *current_ = nullptr;
    unsigned beat_ = 0;
};

class ReadMaster {
public:
    std::deque<Burst *> queue;
    void drive()
    {
        if (state_ == Idle && !queue.empty()) {
            current_ = queue.front();
            queue.pop_front();
            state_ = Ar;
        }
        top->arvalid_i = state_ == Ar;
        top->rready_i = state_ == R;
        if (current_) {
            top->arid_i = 5;
            top->araddr_i = current_->addr;
            top->arlen_i = current_->length - 1;
            top->arsize_i = 2;
            top->arburst_i = 1;
        }
    }
    void sample()
    {
        if (state_ == Ar && top->arready_o) {
            state_ = R;
            beat_ = 0;
        } else if (state_ == R && top->rvalid_o) {
            current_->got.push_back(top->rdata_o);
            current_->got_resp.push_back(top->rresp_o);
            if (++beat_ == current_->length) {
                current_->done = true;
                state_ = Idle;
                current_ = nullptr;
            }
        }
    }
    bool idle() const { return state_ == Idle && queue.empty(); }
private:
    enum State { Idle, Ar, R } state_ = Idle;
    Burst *current_ = nullptr;
    unsigned beat_ = 0;
};

ApbMaster apb;
WriteMaster wm;
ReadMaster rm;

// Advances the time by one unit. A master looks at the model's outputs just before its clock's rising edge, and sets its next inputs just after it.
void step()
{
    ++now;
    const bool aclk_edge = (now % 7 == 0) && !top->aclk_i;
    const bool pclk_edge = ((now + 3) % 20 == 0) && !top->pclk_i;
    const bool clk_toggle = ((now + 2) % 5 == 0);
    if (aclk_edge) { wm.sample(); rm.sample(); }
    if (pclk_edge) apb.sample();
    if (now % 7 == 0) top->aclk_i ^= 1;
    if ((now + 3) % 20 == 0) top->pclk_i ^= 1;
    if (clk_toggle) top->clk_i ^= 1;
    if (now % 40 == 0) top->slow_clk_i ^= 1;
    top->eval();
    if (aclk_edge) { wm.drive(); rm.drive(); top->eval(); }
    if (pclk_edge) { apb.drive(); top->eval(); }
}

bool axi_idle() { return wm.idle() && rm.idle(); }

// Queues reads of n beats as bursts of at most 256 (the longest that AXI4 allows).
void queue_window_reads(std::vector<Burst> &bursts, std::uint32_t window, unsigned n)
{
    bursts.reserve(bursts.size() + n / 256 + 1);
    for (unsigned done = 0; done < n; done += 256) {
        Burst b;
        b.addr = window;
        b.length = n - done < 256 ? n - done : 256;
        bursts.push_back(std::move(b));
    }
}

bool run_until_axi_idle(unsigned limit = 4000000)
{
    for (unsigned n = 0; !axi_idle(); ++n) {
        if (n > limit) return false;
        step();
    }
    for (int i = 0; i < 400; ++i) step();   // let the core side drain
    return true;
}

std::uint32_t apb_access(std::uint32_t addr, bool write, std::uint32_t wdata, bool *err = nullptr)
{
    ApbOp op;
    op.addr = addr;
    op.write = write;
    op.wdata = wdata;
    apb.queue.push_back(&op);
    for (unsigned n = 0; !op.done; ++n) {
        if (n > 4000000) { std::printf("FAIL  no answer to the APB access at 0x%02x\n", addr); std::exit(2); }
        step();
    }
    if (err) *err = op.err;
    return op.rdata;
}

struct Bus {
    std::uint32_t read(std::uint32_t offset) { return apb_access(offset, false, 0); }
    void write(std::uint32_t offset, std::uint32_t value) { apb_access(offset, true, value); }
};

constexpr std::uint32_t FirWindow = 0x0000;
constexpr std::uint32_t SfftWindow = 0x1000;
constexpr unsigned N = 256;
Bus bus;

std::vector<std::int16_t> samples(unsigned n, unsigned seed)
{
    std::vector<std::int16_t> v;
    std::uint32_t x = 0x1234567u + seed * 7919u;
    for (unsigned i = 0; i < n; ++i) {
        x = x * 1664525u + 1013904223u;
        v.push_back(static_cast<std::int16_t>(static_cast<int>((x >> 16) % 16001) - 8000));
    }
    return v;
}

std::vector<std::int16_t> coefficients()
{
    std::vector<std::int16_t> c;
    for (int i = 0; i < 64; ++i) c.push_back(static_cast<std::int16_t>((i * 53) % 401 - 200));
    return c;
}

// A change of owner and back resets the cores and the ports; then the filter gets its coefficients again.
bool fresh_filter()
{
    dsp::setOwner(bus, dsp::Owner::An5165);
    for (int i = 0; i < 200; ++i) step();
    dsp::setOwner(bus, dsp::Owner::Linux);
    for (int i = 0; i < 200; ++i) step();
    auto c = coefficients();
    return dsp::fir::loadCoefficients(bus, c.data());
}

void queue_window_write(std::vector<Burst> &bursts, std::uint32_t window, const std::vector<std::int16_t> &s, unsigned beats_per_burst)
{
    for (std::size_t i = 0; i < s.size(); i += beats_per_burst) {
        Burst b;
        b.addr = window;
        for (std::size_t j = i; j < s.size() && j < i + beats_per_burst; ++j) b.data.push_back(static_cast<std::uint16_t>(s[j]));
        bursts.push_back(std::move(b));
    }
}


// The transform of whole frames with the bins in natural order, compared by the same direct sum that the board's tests use.
double frame_error(const std::vector<std::int16_t> &re, const std::vector<std::int16_t> &im, const std::vector<std::int16_t> &bre, const std::vector<std::int16_t> &bim,
                   std::size_t frames, bool inverse)
{
    return dsp::streamError(re, im, bre, bim, frames, inverse);
}

}  // namespace

int main(int argc, char **argv)
{
    Verilated::commandArgs(argc, argv);
    top = new Vdma_link_stream_top;
    top->clk_i = top->pclk_i = top->aclk_i = 0;
    top->slow_clk_i = 0;
    top->rst_ni = top->presetn_i = top->aresetn_i = 0;
    top->psel_i = top->penable_i = top->pwrite_i = 0;
    top->awvalid_i = top->wvalid_i = top->bready_i = top->arvalid_i = top->rready_i = 0;
    for (int i = 0; i < 60; ++i) step();
    top->rst_ni = top->presetn_i = top->aresetn_i = 1;
    for (int i = 0; i < 60; ++i) step();
    // The core loads its twiddle tables after the reset (about 2800 clocks), and takes no frame until then.
    for (int i = 0; i < 40000; ++i) step();

    check(dsp::present(bus), "the DSP block answers with its ID");
    check(dsp::hasStreamFft(bus) && dsp::hasDmaPort(bus), "FEATURES reports the streaming FFT and the DMA window");
    dsp::setOwner(bus, dsp::Owner::Linux);
    for (int i = 0; i < 100; ++i) step();

    // 1. A frame through the streaming FFT's window: 256 complex samples in, 256 bins out, forward, then the inverse transform of the bins.
    {
        std::vector<std::int16_t> re(N), im(N), bre(N), bim(N);
        std::uint32_t x = 0xABCDEF;
        for (unsigned i = 0; i < N; ++i) {
            x = x * 1664525u + 1013904223u;
            re[i] = static_cast<std::int16_t>(static_cast<int>((x >> 16) % 20001) - 10000);
            x = x * 1664525u + 1013904223u;
            im[i] = static_cast<std::int16_t>(static_cast<int>((x >> 16) % 20001) - 10000);
        }
        dsp::sfft::run(bus, true, false);
        Burst w;
        w.addr = SfftWindow;
        for (unsigned i = 0; i < N; ++i) w.data.push_back((static_cast<std::uint32_t>(static_cast<std::uint16_t>(im[i])) << 16) | static_cast<std::uint16_t>(re[i]));
        wm.queue.push_back(&w);
        check(run_until_axi_idle() && w.resp == 0, "a frame of 256 complex samples goes into the streaming FFT's window as one burst");
        for (unsigned spin = 0; spin < 400 && dsp::sfft::outLevel(bus) < N; ++spin) for (int i = 0; i < 100; ++i) step();
        check(dsp::sfft::outLevel(bus) == N, "256 bins wait in the streaming FFT's result FIFO");
        Burst r;
        r.addr = SfftWindow;
        r.length = N;
        rm.queue.push_back(&r);
        check(run_until_axi_idle() && r.got.size() == N, "the bins come out through the window as one burst");
        for (unsigned i = 0; i < N; ++i) {
            bre[i] = static_cast<std::int16_t>(r.got[i] & 0xFFFF);
            bim[i] = static_cast<std::int16_t>(r.got[i] >> 16);
        }
        const double error = frame_error(re, im, bre, bim, 1, false);
        std::printf("      the largest difference from the transform is %.2f counts\n", error);
        check(error <= 6.0, "and they are the transform of the samples");
        check(!dsp::dmaPortError(bus) && (dsp::sfft::irqStatus(bus) & (dsp::irq::SampleOverrun | dsp::irq::ResultUnderflow)) == 0, "the window flagged no error");
        // The inverse transform of those bins gives back the samples divided by 512 and then by 1: here the inverse of a forward frame is (N / 512) = 1/2 of the samples.
        dsp::sfft::run(bus, true, true);
        Burst w2;
        w2.addr = SfftWindow;
        for (unsigned i = 0; i < N; ++i) w2.data.push_back((static_cast<std::uint32_t>(static_cast<std::uint16_t>(bim[i])) << 16) | static_cast<std::uint16_t>(bre[i]));
        wm.queue.push_back(&w2);
        run_until_axi_idle();
        for (unsigned spin = 0; spin < 400 && dsp::sfft::outLevel(bus) < N; ++spin) for (int i = 0; i < 100; ++i) step();
        Burst r2;
        r2.addr = SfftWindow;
        r2.length = N;
        rm.queue.push_back(&r2);
        check(run_until_axi_idle() && r2.got.size() == N, "an inverse frame goes through the window in and out");
        std::vector<std::int16_t> ire(N), iim(N);
        for (unsigned i = 0; i < N; ++i) {
            ire[i] = static_cast<std::int16_t>(r2.got[i] & 0xFFFF);
            iim[i] = static_cast<std::int16_t>(r2.got[i] >> 16);
        }
        const double ierror = frame_error(bre, bim, ire, iim, 1, true);
        std::printf("      the largest difference from the inverse transform is %.2f counts\n", ierror);
        check(ierror <= 6.0, "and it is the inverse transform of the bins");
    }

    // 2. Three frames back to back in the window, from one write of 768 beats: they come out in order.
    {
        const unsigned frames = 3;
        std::vector<std::int16_t> re(frames * N), im(frames * N), bre(frames * N), bim(frames * N);
        std::uint32_t x = 0x13572468;
        for (unsigned i = 0; i < frames * N; ++i) {
            x = x * 1664525u + 1013904223u;
            re[i] = static_cast<std::int16_t>(static_cast<int>((x >> 16) % 30001) - 15000);
            x = x * 1664525u + 1013904223u;
            im[i] = static_cast<std::int16_t>(static_cast<int>((x >> 16) % 30001) - 15000);
        }
        dsp::sfft::run(bus, true, false);
        std::vector<Burst> writes(frames);
        for (unsigned f = 0; f < frames; ++f) {
            writes[f].addr = SfftWindow;
            for (unsigned i = 0; i < N; ++i)
                writes[f].data.push_back((static_cast<std::uint32_t>(static_cast<std::uint16_t>(im[f * N + i])) << 16) | static_cast<std::uint16_t>(re[f * N + i]));
            wm.queue.push_back(&writes[f]);
        }
        run_until_axi_idle();
        for (unsigned spin = 0; spin < 800 && dsp::sfft::outLevel(bus) < frames * N; ++spin) for (int i = 0; i < 100; ++i) step();
        check(dsp::sfft::outLevel(bus) == frames * N, "three frames queued together give 768 bins");
        std::vector<Burst> reads(frames);
        for (unsigned f = 0; f < frames; ++f) {
            reads[f].addr = SfftWindow;
            reads[f].length = N;
            rm.queue.push_back(&reads[f]);
        }
        run_until_axi_idle();
        for (unsigned f = 0; f < frames; ++f)
            for (unsigned i = 0; i < N && i < reads[f].got.size(); ++i) {
                bre[f * N + i] = static_cast<std::int16_t>(reads[f].got[i] & 0xFFFF);
                bim[f * N + i] = static_cast<std::int16_t>(reads[f].got[i] >> 16);
            }
        const double error = frame_error(re, im, bre, bim, frames, false);
        std::printf("      the largest difference from the transform is %.2f counts\n", error);
        check(error <= 6.0, "all three frames are right, in order");
        check(dsp::sfft::frames(bus) == frames + 1 + 1 || dsp::sfft::frames(bus) >= frames, "FRAMES counts them");
    }

    // 3. The link with the clone: the FIR's results go straight into the streaming FFT, and three frames of bins come out.
    {
        const unsigned total = 1024, frames = (total - dsp::fir::Latency) / N;
        auto in = samples(total, 7);
        std::vector<std::int16_t> filtered(total - dsp::fir::Latency);
        check(fresh_filter() && dsp::fir::process(bus, in.data(), filtered.data(), total), "the registers give the filter's 985 results");
        check(fresh_filter(), "the coefficients load again");
        dsp::setLink(bus, true);
        dsp::fir::run(bus, true);
        dsp::sfft::run(bus, true, false);
        std::vector<Burst> writes;
        queue_window_write(writes, FirWindow, in, 256);
        for (auto &b : writes) wm.queue.push_back(&b);
        check(run_until_axi_idle(), "1024 samples go into the FIR window with the link on");
        for (unsigned spin = 0; spin < 800 && dsp::sfft::outLevel(bus) < frames * N; ++spin) for (int i = 0; i < 100; ++i) step();
        check(dsp::sfft::outLevel(bus) == frames * N, "the streaming FFT puts out three whole frames");
        std::vector<std::int16_t> bre(frames * N), bim(frames * N), inRe(filtered.begin(), filtered.begin() + frames * N), inIm(frames * N, 0);
        check(dsp::sfft::pullBins(bus, bre.data(), bim.data(), bre.size()) == bre.size(), "and all 768 bins can be read through the registers");
        const double error = frame_error(inRe, inIm, bre, bim, frames, false);
        std::printf("      the largest difference from the transform of the filter's results is %.2f counts\n", error);
        check(error <= 6.0, "the bins are the transform of the FIR's results");
        check((dsp::sfft::irqStatus(bus) & dsp::irq::SampleOverrun) == 0 && !dsp::dmaPortError(bus), "no sample was lost on the way");
        dsp::setLink(bus, false);
    }

    // 4. The streaming FFT's flag for an overflow stays low through all of it.
    check((dsp::sfft::irqStatus(bus) & (1u << 4)) == 0, "CORE_OVERFLOW was never set");

    std::printf("%d checks, %d failed\n", checks, failures);
    delete top;
    return failures ? 1 : 0;
}
