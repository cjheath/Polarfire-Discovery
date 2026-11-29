// dma_link_harness.cpp tests the DSP design's DMA window and the link in a Verilator model (dma_link_sim_top.sv): the clone FIR core, a streaming FFT core that records the
// samples that it is given, the register port on the APB bus, and an AXI4 master that bursts into and out of the window. The three clocks (cores, bus,
// AXI) have periods of 10, 40 and 14 time units, so their edges drift against each other.
//
//   Vdma_link_sim_top       exit status 0 when every check passes

#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <deque>
#include <string>
#include <vector>

#include "Vdma_link_sim_top.h"
#include "verilated.h"

#include "../../dsp.hpp"

namespace {

Vdma_link_sim_top *top;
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

}  // namespace

int main(int argc, char **argv)
{
    Verilated::commandArgs(argc, argv);
    top = new Vdma_link_sim_top;
    top->clk_i = top->pclk_i = top->aclk_i = 0;
    top->slow_clk_i = 0;
    top->rst_ni = top->presetn_i = top->aresetn_i = 0;
    top->psel_i = top->penable_i = top->pwrite_i = 0;
    top->awvalid_i = top->wvalid_i = top->bready_i = top->arvalid_i = top->rready_i = 0;
    top->peek_index_i = 0;
    for (int i = 0; i < 60; ++i) step();
    top->rst_ni = top->presetn_i = top->aresetn_i = 1;
    for (int i = 0; i < 60; ++i) step();

    // 1. The registers.
    check(dsp::present(bus), "the DSP block answers with its ID");
    check(dsp::hasStreamFft(bus) && dsp::hasDmaPort(bus), "FEATURES reports the streaming FFT and the DMA window");
    check(!dsp::link(bus), "the link is off after reset");
    bool err = false;
    apb_access(dsp::reg::Link, true, 1, &err);
    check(!err && dsp::link(bus), "a write of 1 to LINK turns the link on, and it reads back 1");
    dsp::setOwner(bus, dsp::Owner::Linux);
    for (int i = 0; i < 100; ++i) step();
    check(!dsp::link(bus), "a change of owner turns the link off");
    check(!dsp::dmaPortError(bus), "STREAM_STATUS is clear");

    // 2. The window against the register path: the same samples give the same results.
    const unsigned n = 300;
    auto in = samples(n, 1);
    std::vector<std::int16_t> reference(n - dsp::fir::Latency);
    check(fresh_filter(), "the coefficients load");
    check(dsp::fir::process(bus, in.data(), reference.data(), n), "the register path gives 261 results for 300 samples");
    {
        check(fresh_filter(), "after a reset the coefficients load again");
        dsp::fir::run(bus, true);
        std::vector<Burst> writes;
        queue_window_write(writes, FirWindow, in, 100);
        for (auto &b : writes) wm.queue.push_back(&b);
        check(run_until_axi_idle(), "300 samples go in through the window as three bursts");
        bool okay = true;
        for (auto &b : writes) okay = okay && b.resp == 0;
        check(okay, "each burst answers OKAY");
        for (unsigned spin = 0; spin < 200 && dsp::fir::outLevel(bus) < n - dsp::fir::Latency; ++spin) for (int i = 0; i < 50; ++i) step();
        check(dsp::fir::outLevel(bus) == n - dsp::fir::Latency, "261 results wait in the FIR's result FIFO");
        std::vector<Burst> reads;
        queue_window_reads(reads, FirWindow, n - dsp::fir::Latency);
        for (auto &b : reads) rm.queue.push_back(&b);
        std::vector<std::uint32_t> got;
        check(run_until_axi_idle(), "261 results come out through the window in two bursts");
        for (auto &b : reads) got.insert(got.end(), b.got.begin(), b.got.end());
        bool same = got.size() == reference.size();
        for (std::size_t i = 0; same && i < reference.size(); ++i) same = static_cast<std::int16_t>(got[i]) == reference[i];
        check(same, "and they are the results that the register path gave");
        check(!dsp::dmaPortError(bus), "STREAM_STATUS is still clear");
    }

    // 3. The link: the FIR's results queue in the streaming FFT's sample FIFO.
    {
        check(fresh_filter(), "the coefficients load before the link test");
        dsp::setLink(bus, true);
        dsp::fir::run(bus, true);
        std::vector<Burst> writes;
        queue_window_write(writes, FirWindow, in, 100);
        for (auto &b : writes) wm.queue.push_back(&b);
        run_until_axi_idle();
        for (unsigned spin = 0; spin < 200 && dsp::sfft::inLevel(bus) < n - dsp::fir::Latency; ++spin) for (int i = 0; i < 50; ++i) step();
        check(dsp::sfft::inLevel(bus) == n - dsp::fir::Latency, "with the link on, 261 results wait in the streaming FFT's sample FIFO");
        check(dsp::fir::outLevel(bus) == 0, "and the FIR's result FIFO is empty");
        check((dsp::sfft::irqStatus(bus) & dsp::irq::SampleOverrun) == 0, "and the streaming FFT flagged no overrun");
        dsp::sfft::run(bus, true);
        for (unsigned spin = 0; spin < 100 && top->captured_o < 256; ++spin) for (int i = 0; i < 50; ++i) step();
        check(top->captured_o == 256, "the streaming FFT takes one frame of 256 samples");
        bool same = true;
        for (unsigned j = 0; same && j < 256; ++j) {
            top->peek_index_i = j;
            top->eval();
            const std::uint32_t v = top->peek_data_o;
            same = (v & 0xFFFF) == static_cast<std::uint16_t>(reference[j]) && (v >> 16) == 0;
        }
        check(same, "its samples are the FIR's results in order, with a zero imaginary part");
        dsp::sfft::run(bus, false);
    }

    // 4. The link holds the FIR back when the streaming FFT's FIFO is full, and loses nothing.
    {
        const unsigned total = 2000;
        auto big = samples(total, 2);
        std::vector<std::int16_t> big_ref(total - dsp::fir::Latency);
        check(fresh_filter() && dsp::fir::process(bus, big.data(), big_ref.data(), total), "the register path gives the 1961 results of 2000 samples");
        check(fresh_filter(), "the coefficients load for the long link test");
        dsp::setLink(bus, true);
        dsp::fir::run(bus, true);
        std::vector<Burst> writes;
        queue_window_write(writes, FirWindow, std::vector<std::int16_t>(big.begin(), big.begin() + 1000), 250);
        for (auto &b : writes) wm.queue.push_back(&b);
        run_until_axi_idle();
        std::vector<Burst> writes2;
        queue_window_write(writes2, FirWindow, std::vector<std::int16_t>(big.begin() + 1000, big.end()), 250);
        for (auto &b : writes2) wm.queue.push_back(&b);
        run_until_axi_idle();
        for (int i = 0; i < 4000; ++i) step();
        const std::uint32_t sfft_level = dsp::sfft::inLevel(bus), fir_waiting = dsp::fir::inLevel(bus);
        std::printf("      streaming FFT sample FIFO: %u, FIR sample FIFO: %u\n", sfft_level, fir_waiting);
        check(sfft_level >= 1008 && sfft_level <= 1024, "2000 samples through the window: the streaming FFT's FIFO fills to its limit");
        check(fir_waiting > 800, "and the FIR holds back the rest in its own sample FIFO");
        check((dsp::sfft::irqStatus(bus) & dsp::irq::SampleOverrun) == 0 && (dsp::fir::irqStatus(bus) & dsp::irq::SampleOverrun) == 0, "with no overrun flag in either");
        dsp::sfft::run(bus, true);
        for (unsigned spin = 0; spin < 400 && top->captured_o < 1024; ++spin) for (int i = 0; i < 50; ++i) step();
        for (int i = 0; i < 20000; ++i) step();
        check(top->captured_o == 1024, "the streaming FFT takes frames until its core holds the most that its output FIFO allows (4 of 256)");
        bool same = true;
        for (unsigned j = 0; same && j < 1024; ++j) {
            top->peek_index_i = j;
            top->eval();
            const std::uint32_t v = top->peek_data_o;
            same = (v & 0xFFFF) == static_cast<std::uint16_t>(big_ref[j]) && (v >> 16) == 0;
        }
        check(same, "and its 1024 samples are the first 1024 results of the filter, in order, whatever the stalls");
        check((dsp::sfft::irqStatus(bus) & dsp::irq::SampleOverrun) == 0 && (dsp::fir::irqStatus(bus) & dsp::irq::SampleOverrun) == 0, "and still no overrun flag");
        check(dsp::fir::inLevel(bus) < fir_waiting, "and the FIR took more samples as the streaming FFT freed room");
        dsp::sfft::run(bus, false);
        dsp::setLink(bus, false);
    }

    // 5. Accesses from the bus while the window streams: none is lost and none fails, and the stream is right.
    {
        const unsigned m = 500;
        auto in2 = samples(m, 3);
        std::vector<std::int16_t> ref2(m - dsp::fir::Latency);
        check(fresh_filter() && dsp::fir::process(bus, in2.data(), ref2.data(), m), "the register path gives the results of 500 samples");
        check(fresh_filter(), "the coefficients load for the sharing test");
        dsp::fir::run(bus, true);
        std::vector<Burst> writes;
        queue_window_write(writes, FirWindow, in2, 250);
        for (auto &b : writes) wm.queue.push_back(&b);
        std::vector<ApbOp> ops(400);
        unsigned bad = 0;
        for (unsigned i = 0; i < ops.size(); ++i) {
            ops[i].addr = (i & 1) ? dsp::reg::fir::InLevel : dsp::reg::fir::Status;
            apb.queue.push_back(&ops[i]);
        }
        for (unsigned n2 = 0; n2 < 4000000 && !(apb.idle() && axi_idle()); ++n2) step();
        for (auto &o : ops) bad += !o.done || o.err;
        if (!(apb.idle() && axi_idle())) std::printf("      apb idle %d, write master idle %d, read master idle %d, bad ops %u\n", apb.idle(), wm.idle(), rm.idle(), bad);
        check(apb.idle() && axi_idle(), "500 samples stream in while the bus makes 400 reads of the FIR's registers");
        check(bad == 0, "every bus read finished without an error");
        bool okay = true;
        for (auto &b : writes) okay = okay && b.resp == 0;
        check(okay, "and the bursts answered OKAY");
        for (unsigned spin = 0; spin < 200 && dsp::fir::outLevel(bus) < m - dsp::fir::Latency; ++spin) for (int i = 0; i < 50; ++i) step();
        std::vector<Burst> reads;
        queue_window_reads(reads, FirWindow, m - dsp::fir::Latency);
        for (auto &b : reads) rm.queue.push_back(&b);
        std::vector<ApbOp> ops2(300);
        for (unsigned i = 0; i < ops2.size(); ++i) {
            ops2[i].addr = dsp::reg::fir::OutLevel;
            apb.queue.push_back(&ops2[i]);
        }
        for (unsigned n2 = 0; n2 < 4000000 && !(apb.idle() && axi_idle()); ++n2) step();
        bad = 0;
        for (auto &o : ops2) bad += !o.done || o.err;
        std::vector<std::uint32_t> got2;
        for (auto &b : reads) got2.insert(got2.end(), b.got.begin(), b.got.end());
        bool same = got2.size() == ref2.size();
        for (std::size_t i = 0; same && i < ref2.size(); ++i) same = static_cast<std::int16_t>(got2[i]) == ref2[i];
        check(bad == 0 && same, "461 results stream out while the bus makes 300 reads, and they are the filter's results");
        check(!dsp::dmaPortError(bus), "STREAM_STATUS is clear after all of it");
        std::printf("      the bus's access met the window's in the same clock %u times\n", static_cast<unsigned>(top->collisions_o));
        check(top->collisions_o > 5, "and the two did meet, so the sharing logic ran");
    }

    std::printf("%d checks, %d failed\n", checks, failures);
    delete top;
    return failures ? 1 : 0;
}
