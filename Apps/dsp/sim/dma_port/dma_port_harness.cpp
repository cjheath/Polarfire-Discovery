// dma_port_harness.cpp tests dsp_dma_port in a Verilator model (dma_port_sim_top.sv): AXI4 bursts into and out of two stream-port models, with the AXI clock and the
// core clock at different rates and phases.
//
//   Vdma_port_sim_top       exit status 0 when every check passes
//
// The AXI clock period is 14 time units and the core clock's is 10, so the clocks drift against each other.

#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <deque>
#include <string>
#include <vector>

#include "Vdma_port_sim_top.h"
#include "verilated.h"

namespace {

Vdma_port_sim_top *top;
unsigned long long now = 0;
bool aclk_rose = false;
int checks = 0, failures = 0;

void check(bool ok, const std::string &what)
{
    ++checks;
    if (!ok) {
        ++failures;
        std::printf("FAIL  %s\n", what.c_str());
    } else {
        std::printf("ok    %s\n", what.c_str());
    }
}

void step()
{
    ++now;
    aclk_rose = false;
    if (now % 7 == 0) {
        top->aclk_i ^= 1;
        aclk_rose = top->aclk_i;
    }
    if ((now + 2) % 5 == 0) top->clk_i ^= 1;
    top->eval();
}

void settle() { top->eval(); }

void edge()   // runs to the next rising edge of the AXI clock
{
    do step(); while (!aclk_rose);
}

struct Burst {
    std::uint32_t addr;
    std::vector<std::uint32_t> data;     // writes: the beats; reads: the beats to expect are in 'expect'
    std::vector<std::uint8_t> strobes;   // writes: a strobe for each beat (empty: all 0xF)
    unsigned size = 2;
    unsigned type = 1;                   // 0 FIXED, 1 INCR, 2 WRAP
    unsigned length = 0;                 // reads: the number of beats
    // results
    unsigned resp = 0;
    std::vector<std::uint32_t> got;
    std::vector<unsigned> got_resp;
    bool last_ok = true;
    bool id_ok = true;
    bool done = false;
};

// One AXI write master and one read master, each running a queue of bursts.
class WriteMaster {
public:
    std::deque<Burst *> queue;
    void drive()
    {
        top->awvalid_i = state_ == Aw;
        top->wvalid_i = state_ == W;
        top->bready_i = state_ == B;
        if (current_) {
            top->awid_i = id_;
            top->awaddr_i = current_->addr;
            top->awlen_i = current_->data.size() - 1;
            top->awsize_i = current_->size;
            top->awburst_i = current_->type;
        }
        if (state_ == W) {
            top->wdata_i = current_->data[beat_];
            top->wstrb_i = current_->strobes.empty() ? 0xF : current_->strobes[beat_];
            top->wlast_i = beat_ + 1 == current_->data.size();
        }
        if (state_ == Idle && !queue.empty()) {
            current_ = queue.front();
            queue.pop_front();
            id_ = (id_ + 1) & 0xF;
            state_ = Aw;
            top->awvalid_i = 1;
            top->awid_i = id_;
            top->awaddr_i = current_->addr;
            top->awlen_i = current_->data.size() - 1;
            top->awsize_i = current_->size;
            top->awburst_i = current_->type;
        }
    }
    void sample()   // before the clock edge
    {
        if (state_ == Aw && top->awready_o) {
            state_ = W;
            beat_ = 0;
        } else if (state_ == W && top->wready_o) {
            if (++beat_ == current_->data.size()) state_ = B;
        } else if (state_ == B && top->bvalid_o) {
            current_->resp = top->bresp_o;
            current_->id_ok = top->bid_o == id_;
            current_->done = true;
            state_ = Idle;
            current_ = nullptr;
        }
    }
    bool idle() const { return state_ == Idle && queue.empty(); }
private:
    enum State { Idle, Aw, W, B } state_ = Idle;
    Burst *current_ = nullptr;
    unsigned beat_ = 0, id_ = 0;
};

class ReadMaster {
public:
    std::deque<Burst *> queue;
    unsigned ready_percent = 100;     // how often RREADY is high
    void drive()
    {
        if (state_ == Idle && !queue.empty()) {
            current_ = queue.front();
            queue.pop_front();
            id_ = (id_ + 5) & 0xF;
            state_ = Ar;
        }
        top->arvalid_i = state_ == Ar;
        if (current_) {
            top->arid_i = id_;
            top->araddr_i = current_->addr;
            top->arlen_i = current_->length - 1;
            top->arsize_i = current_->size;
            top->arburst_i = current_->type;
        }
        ready_ = state_ == R && (std::rand() % 100) < static_cast<int>(ready_percent);
        top->rready_i = ready_;
    }
    void sample()
    {
        if (state_ == Ar && top->arready_o) {
            state_ = R;
            beat_ = 0;
        } else if (state_ == R && top->rvalid_o && ready_) {
            current_->got.push_back(top->rdata_o);
            current_->got_resp.push_back(top->rresp_o);
            if (top->rid_o != id_) current_->id_ok = false;
            bool last_expected = beat_ + 1 == current_->length;
            if (static_cast<bool>(top->rlast_o) != last_expected) current_->last_ok = false;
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
    unsigned beat_ = 0, id_ = 0;
    bool ready_ = false;
};

WriteMaster wm;
ReadMaster rm;

// Runs AXI clock cycles until both masters have finished, then lets the core side drain.
bool run(unsigned limit = 200000)
{
    unsigned n = 0;
    while (!(wm.idle() && rm.idle())) {
        if (++n > limit) return false;
        wm.drive();
        rm.drive();
        settle();
        wm.sample();
        rm.sample();
        edge();
    }
    wm.drive();
    rm.drive();
    for (int i = 0; i < 40; ++i) edge();
    return true;
}

constexpr std::uint32_t FirWindow = 0x0000, SfftWindow = 0x1000, NoWindow = 0x2000;
constexpr unsigned Okay = 0, SlvErr = 2, DecErr = 3;

std::uint32_t sext16(std::uint32_t v) { return static_cast<std::uint32_t>(static_cast<std::int32_t>(static_cast<std::int16_t>(v & 0xFFFF))); }

Burst write_burst(std::uint32_t window, std::vector<std::uint32_t> data, unsigned type = 1)
{
    Burst b;
    b.addr = window;
    b.data = std::move(data);
    b.type = type;
    return b;
}

Burst read_burst(std::uint32_t window, unsigned beats, unsigned type = 1)
{
    Burst b;
    b.addr = window;
    b.length = beats;
    b.type = type;
    return b;
}

std::vector<std::uint32_t> ramp(std::uint32_t base, unsigned n)
{
    std::vector<std::uint32_t> v;
    for (unsigned i = 0; i < n; ++i) v.push_back(base + i * 0x01010101u + i);
    return v;
}

}  // namespace

int main(int argc, char **argv)
{
    Verilated::commandArgs(argc, argv);
    top = new Vdma_port_sim_top;
    top->aclk_i = 0;
    top->clk_i = 0;
    top->rst_ni = 0;
    top->awvalid_i = top->wvalid_i = top->bready_i = top->arvalid_i = top->rready_i = 0;
    top->clear_error_i = 0;
    for (int i = 0; i < 20; ++i) step();
    top->rst_ni = 1;
    for (int i = 0; i < 20; ++i) step();

    // 1. A burst of writes to the FIR window queues those samples, and a burst of reads returns them in order.
    {
        Burst w = write_burst(FirWindow, ramp(0x1111, 16));
        Burst r = read_burst(FirWindow, 16);
        wm.queue.push_back(&w);
        check(run(), "a write burst to the FIR window finishes");
        check(w.resp == Okay && w.id_ok, "and answers OKAY with its id");
        check(top->fir_queued_o == 16, "and the FIR port has 16 samples queued");
        rm.queue.push_back(&r);
        check(run(), "a read burst from the FIR window finishes");
        bool same = r.got.size() == 16;
        for (unsigned i = 0; same && i < 16; ++i) same = r.got[i] == sext16(w.data[i]);
        check(same, "and returns the samples in order, as 16 bits sign-extended");
        check(r.last_ok && r.id_ok, "RLAST marks the last beat only and RID matches");
        bool all_okay = true;
        for (unsigned x : r.got_resp) all_okay = all_okay && x == Okay;
        check(all_okay, "every read beat answers OKAY");
        check(top->fir_queued_o == 0 && top->fir_underflows_o == 0, "the FIR port is empty and had no underflow");
    }

    // 2. FIXED bursts, and a long burst in the streaming FFT window.
    {
        Burst w = write_burst(SfftWindow, ramp(0xA5000001u, 64), 0);
        Burst r = read_burst(SfftWindow, 64, 0);
        wm.queue.push_back(&w);
        check(run(), "a FIXED write burst of 64 beats to the streaming FFT window finishes");
        check(top->sfft_queued_o == 64 && w.resp == Okay, "and queues 64 complex samples");
        rm.queue.push_back(&r);
        check(run(), "a FIXED read burst of 64 beats finishes");
        bool same = r.got.size() == 64;
        for (unsigned i = 0; same && i < 64; ++i) same = r.got[i] == w.data[i];
        check(same, "and returns all 32 bits of every sample in order");
    }

    // 3. Addresses outside the windows.
    {
        Burst w = write_burst(NoWindow, ramp(5, 4));
        Burst r = read_burst(NoWindow, 4);
        wm.queue.push_back(&w);
        rm.queue.push_back(&r);
        check(run(), "bursts outside the windows finish");
        bool zero = r.got.size() == 4;
        bool decerr = zero;
        for (unsigned i = 0; zero && i < 4; ++i) { zero = r.got[i] == 0; decerr = decerr && r.got_resp[i] == DecErr; }
        check(w.resp == DecErr, "a write outside the windows answers DECERR");
        check(zero && decerr, "a read outside the windows returns 4 beats of 0 with DECERR");
        check(top->fir_queued_o == 0 && top->sfft_queued_o == 0, "and nothing reached a port");
    }

    // 4. Unsupported bursts and partial strobes.
    {
        Burst w16 = write_burst(FirWindow, ramp(7, 3));
        w16.size = 1;
        Burst rwrap = read_burst(FirWindow, 3, 2);
        Burst strobes = write_burst(FirWindow, ramp(0x40, 4));
        strobes.strobes = {0xF, 0xF, 0x3, 0xF};
        wm.queue.push_back(&w16);
        wm.queue.push_back(&strobes);
        rm.queue.push_back(&rwrap);
        check(run(), "unsupported bursts finish");
        check(w16.resp == SlvErr, "a 16-bit write burst answers SLVERR");
        bool slv = rwrap.got.size() == 3;
        for (unsigned i = 0; slv && i < 3; ++i) slv = rwrap.got_resp[i] == SlvErr && rwrap.got[i] == 0;
        check(slv, "a WRAP read burst returns 0 with SLVERR for each beat");
        check(strobes.resp == SlvErr, "a burst with a partial strobe answers SLVERR");
        check(top->fir_queued_o == 3, "and the beat with the partial strobe was dropped (3 of 4 queued)");
        Burst drain = read_burst(FirWindow, 3);
        rm.queue.push_back(&drain);
        run();
        check(drain.got.size() == 3 && drain.got[0] == sext16(0x40) && drain.got[2] == sext16(0x40 + 3 * 0x01010101u + 3),
              "the queued samples are the beats with full strobes");
        Burst zero = write_burst(FirWindow, ramp(0x90, 4));
        zero.strobes = {0xF, 0x0, 0xF, 0x0};
        wm.queue.push_back(&zero);
        run();
        check(zero.resp == Okay && top->fir_queued_o == 2, "beats with a byte strobe of 0 are accepted and dropped: OKAY, and 2 of 4 queued");
        Burst drain2 = read_burst(FirWindow, 2);
        rm.queue.push_back(&drain2);
        run();
    }

    // 5. Reading an empty port gives 0 and counts an underflow, without a stall.
    {
        unsigned before = top->fir_underflows_o;
        Burst r = read_burst(FirWindow, 5);
        rm.queue.push_back(&r);
        check(run(), "a read burst from an empty FIR port finishes");
        bool zero = r.got.size() == 5, okay = zero;
        for (unsigned i = 0; zero && i < 5; ++i) { zero = r.got[i] == 0; okay = okay && r.got_resp[i] == Okay; }
        check(zero && okay, "and returns 5 beats of 0 with OKAY");
        check(top->fir_underflows_o == before + 5, "and the port counted 5 underflows");
    }

    // 6. A burst longer than the port's queue: the port drops what it cannot hold and counts it, and the burst does not stall.
    {
        unsigned before = top->fir_dropped_o;
        Burst w = write_burst(FirWindow, ramp(0x300, 70));
        wm.queue.push_back(&w);
        check(run(), "a burst of 70 into a port that holds 64 finishes");
        check(top->fir_queued_o == 64 && top->fir_dropped_o == before + 6, "and the port holds 64 and counted 6 dropped");
        Burst r = read_burst(FirWindow, 64);
        rm.queue.push_back(&r);
        run();
        bool same = r.got.size() == 64;
        for (unsigned i = 0; same && i < 64; ++i) same = r.got[i] == sext16(w.data[i]);
        check(same, "and the 64 that it kept are the first 64");
    }

    // 7. Reads and writes at the same time, in different windows, with a slow reader.
    {
        Burst fill = write_burst(SfftWindow, ramp(0xC0000000u, 60));
        wm.queue.push_back(&fill);
        run();
        Burst w = write_burst(FirWindow, ramp(0x500, 50));
        Burst r = read_burst(SfftWindow, 60);
        rm.ready_percent = 40;
        wm.queue.push_back(&w);
        rm.queue.push_back(&r);
        check(run(), "a write burst and a read burst at the same time finish, with the reader slow");
        rm.ready_percent = 100;
        bool same = r.got.size() == 60;
        for (unsigned i = 0; same && i < 60; ++i) same = r.got[i] == fill.data[i];
        check(same && w.resp == Okay, "and both are right");
        Burst drain = read_burst(FirWindow, 50);
        rm.queue.push_back(&drain);
        run();
        same = drain.got.size() == 50;
        for (unsigned i = 0; same && i < 50; ++i) same = drain.got[i] == sext16(w.data[i]);
        check(same, "and the FIR samples written meanwhile are all there");
    }

    // 8. Many bursts of random lengths and windows, back to back, with random read stalls.
    {
        std::srand(12345);
        unsigned bad = 0, bursts = 0;
        rm.ready_percent = 70;
        for (int round = 0; round < 300; ++round) {
            unsigned n = 1 + std::rand() % 40;
            std::uint32_t window = (std::rand() & 1) ? SfftWindow : FirWindow;
            Burst w = write_burst(window, ramp(static_cast<std::uint32_t>(std::rand()), n), std::rand() & 1);
            Burst r = read_burst(window, n, std::rand() & 1);
            wm.queue.push_back(&w);
            if (!run()) { bad = 1000000; break; }
            rm.queue.push_back(&r);
            if (!run()) { bad = 1000000; break; }
            ++bursts;
            for (unsigned i = 0; i < n; ++i) {
                std::uint32_t want = window == FirWindow ? sext16(w.data[i]) : w.data[i];
                if (r.got.size() != n || r.got[i] != want) { ++bad; break; }
            }
            if (!r.last_ok || !r.id_ok || !w.id_ok || w.resp != Okay) ++bad;
        }
        rm.ready_percent = 100;
        check(bad == 0, "300 random write-then-read bursts of 1 to 40 beats all return what was written (" + std::to_string(bursts) + " done)");
    }

    // 9. Streaming: the writer and the reader run together on the same window, one burst behind, for a long time.
    {
        const unsigned count = 400, size = 16;
        std::vector<Burst> writes, reads;
        writes.reserve(count);
        reads.reserve(count);
        for (unsigned i = 0; i < count; ++i) {
            writes.push_back(write_burst(SfftWindow, ramp(0x70000000u + i * 977, size)));
            reads.push_back(read_burst(SfftWindow, size));
        }
        // The writer runs at most three bursts ahead of the reader, so that the port never holds more than it can, and the reader starts a burst only
        // after the writer has finished the one that it reads.
        unsigned next_write = 0, next_read = 0, cycles = 0;
        while (next_read < count && cycles++ < 2000000) {
            if (wm.idle() && next_write < count && next_write < next_read + 3) wm.queue.push_back(&writes[next_write++]);
            if (rm.idle() && next_read < next_write && writes[next_read].done) rm.queue.push_back(&reads[next_read++]);
            wm.drive();
            rm.drive();
            settle();
            wm.sample();
            rm.sample();
            edge();
        }
        check(run(2000000) && next_read == count, "400 bursts of 16 each way, at the same time, finish");
        unsigned wrong = 0;
        for (unsigned i = 0; i < count; ++i)
            for (unsigned j = 0; j < size; ++j)
                if (reads[i].got.size() != size || reads[i].got[j] != writes[i].data[j]) { ++wrong; break; }
        check(wrong == 0 && top->sfft_dropped_o == 0 && top->sfft_underflows_o == 0,
              "and every beat comes back in order, with no sample dropped and no read of an empty queue (" + std::to_string(wrong) + " wrong)");
    }

    std::printf("%d checks, %d failed\n", checks, failures);
    delete top;
    return failures ? 1 : 0;
}
