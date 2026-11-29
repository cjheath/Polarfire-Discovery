// dsp_harness.cpp runs the DSP port's C++ tests (../dsp_tests.hpp) on the design's HDL, in a Verilator model. The tests are the ones that
// dsp_test.cpp runs on the board, with a SimBus in place of the UioBus, so the same code is checked against the model first. Around
// them are checks that need the demo's own UART protocol and the interrupt pin, which the board's Linux cannot reach:
//
//   Vdsp_sim_top <vector file>     exit status 0 when every check passes
//
// The bus clock (pclk) is a quarter of the cores' clock (clk), and their edges never coincide.

#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <deque>
#include <vector>

#include "Vdsp_sim_top.h"
#include "verilated.h"

#include "../dsp_tests.hpp"

class SimBus {
public:
    explicit SimBus(Vdsp_sim_top &top) : top_(top)
    {
        top_.psel_i = 0;
        top_.penable_i = 0;
        top_.pwrite_i = 0;
        top_.paddr_i = 0;
        top_.pwdata_i = 0;
        top_.slow_clk_i = 0;
        top_.uart_rx_data_i = 0;
        top_.uart_rx_ready_i = 0;
        top_.uart_tx_ready_i = 1;
        top_.rst_ni = 0;
        top_.presetn_i = 0;
        run(4);
        top_.rst_ni = 1;
        top_.presetn_i = 1;
        run(4);
    }

    std::uint32_t read(std::uint32_t offset)
    {
        std::uint32_t data = 0;
        access(offset, false, 0, &data);
        return data;
    }

    void write(std::uint32_t offset, std::uint32_t value)
    {
        std::uint32_t unused = 0;
        access(offset, true, value, &unused);
    }

    // Idle periods of the bus clock.
    void run(unsigned periods)
    {
        for (unsigned i = 0; i < periods; ++i) period();
    }

    bool irqPin() const { return top_.irq_o; }
    bool softwareOwns() const { return top_.linux_owns_o; }
    bool lastAccessFailed() const { return failed_; }

    // The demo's UART, from the host's side: bytes that the host sends, and bytes that the demo sends back.
    void sendByte(std::uint8_t byte) { rx_.push_back(byte); }
    void sendWord(std::int16_t word)
    {
        sendByte(static_cast<std::uint8_t>(static_cast<std::uint16_t>(word) >> 8));
        sendByte(static_cast<std::uint8_t>(word & 0xff));
    }
    void forgetReceived() { tx_.clear(); }

    // Runs until the demo has sent n bytes, or until the limit. Returns whether it has.
    bool waitReceived(std::size_t n, unsigned limitPeriods)
    {
        for (unsigned i = 0; i < limitPeriods && tx_.size() < n; ++i) period();
        return tx_.size() >= n;
    }
    const std::vector<std::uint8_t>& received() const { return tx_; }

private:
    // One bus clock is 8 half steps: pclk rises at step 0, and clk rises at the odd steps, so four clk periods fit in one pclk period.
    void halfStep()
    {
        step_ = (step_ + 1) & 7;
        if (++slowSteps_ == 8) {   // the slow clock (25 MHz) is one eighth of the cores' clock: it changes every 8 half steps
            slowSteps_ = 0;
            top_.slow_clk_i ^= 1;
        }
        top_.pclk_i = step_ < 4;
        top_.clk_i = step_ & 1;
        top_.eval();
        if (step_ & 1) uartModel();
    }

    void period()
    {
        for (int i = 0; i < 8; ++i) halfStep();
    }

    // COREUART's parallel interface: the host's byte is ready until the demo strobes it, and a byte that the demo writes is taken.
    void uartModel()
    {
        if (!top_.uart_read_strobe_no && rxReady_) {
            rx_.pop_front();
            rxReady_ = false;
            rxGap_ = 2;
        }
        if (!rxReady_) {
            if (rxGap_ > 0) --rxGap_;
            else if (!rx_.empty()) rxReady_ = true;
        }
        top_.uart_rx_ready_i = rxReady_;
        top_.uart_rx_data_i = rx_.empty() ? 0 : rx_.front();

        if (!top_.uart_write_strobe_no && txReady_) {
            tx_.push_back(top_.uart_tx_data_o);
            txReady_ = false;
            txGap_ = 2;
        } else if (!txReady_ && --txGap_ <= 0) {
            txReady_ = true;
        }
        top_.uart_tx_ready_i = txReady_;
    }

    // An APB transfer: a setup period, then access periods until PREADY. PREADY is read at the end of a period, just before the clock
    // edge that completes the transfer. The inputs change after that edge.
    void access(std::uint32_t offset, bool write, std::uint32_t value, std::uint32_t *data)
    {
        top_.paddr_i = offset;
        top_.pwrite_i = write;
        top_.pwdata_i = value;
        top_.psel_i = 1;
        top_.penable_i = 0;
        period();
        top_.penable_i = 1;
        for (unsigned waited = 0;; ++waited) {
            period();
            if (top_.pready_o) break;
            if (waited > 4000) {
                std::printf("FAIL  no PREADY for the access at 0x%02x\n", offset);
                std::exit(2);
            }
        }
        *data = top_.prdata_o;
        failed_ = top_.pslverr_o;
        halfStep();
        top_.psel_i = 0;
        top_.penable_i = 0;
        top_.pwrite_i = 0;
        for (int i = 1; i < 8; ++i) halfStep();
    }

    Vdsp_sim_top &top_;
    unsigned step_ = 7;
    unsigned slowSteps_ = 0;
    bool failed_ = false;
    std::deque<std::uint8_t> rx_;
    std::vector<std::uint8_t> tx_;
    bool rxReady_ = false;
    int rxGap_ = 0;
    bool txReady_ = true;
    int txGap_ = 0;
};

namespace {

int failures = 0;
int checks = 0;

void check(bool condition, const char *what)
{
    ++checks;
    if (!condition) {
        ++failures;
        std::printf("FAIL  %s\n", what);
    } else {
        std::printf("ok    %s\n", what);
    }
}

struct DemoRun {
    bool complete = false;
    std::vector<std::int16_t> fir, fftRe, fftIm;
};

// A run of the demo's protocol (AN5165.hdl/DemoHardware.md section 3): the run request, 64 coefficients and 1024 samples, then 1024 FIR
// results and 256 real and 256 imaginary bins. The host connects first.
DemoRun demoRun(SimBus &bus, const std::int16_t *coefficients, const std::int16_t *samples)
{
    DemoRun run;
    bus.forgetReceived();
    bus.sendByte('h');
    for (unsigned i = 0; i < dsp::NumCoefficients; ++i) bus.sendWord(coefficients[i]);
    for (unsigned i = 0; i < 1024; ++i) bus.sendWord(samples[i]);
    run.complete = bus.waitReceived(3 + 2 * 1536, 400000);
    if (!run.complete) return run;
    const auto &bytes = bus.received();
    run.complete = bytes[0] == 'a' && bytes[1] == 'r' && bytes[2] == 'i';
    auto word = [&](std::size_t index) {
        return static_cast<std::int16_t>((bytes[3 + 2 * index] << 8) | bytes[4 + 2 * index]);
    };
    for (std::size_t i = 0; i < 1024; ++i) run.fir.push_back(word(i));
    for (std::size_t i = 0; i < 256; ++i) run.fftRe.push_back(word(1024 + i));
    for (std::size_t i = 0; i < 256; ++i) run.fftIm.push_back(word(1280 + i));
    return run;
}

bool demoConnects(SimBus &bus)
{
    bus.forgetReceived();
    bus.sendByte('9');
    return bus.waitReceived(1, 4000) && bus.received()[0] == 'F';
}

// The demo's results against the expected FIR results, and against the software port's FFT of the same window.
void checkDemoRun(SimBus &bus, const DemoRun &run, const dsp::FirCase &c, const char *when)
{
    char what[160];
    std::snprintf(what, sizeof what, "(simulation) %s: the demo completes a run", when);
    check(run.complete, what);
    if (!run.complete) return;
    std::size_t wrong = 0;
    for (std::size_t n = dsp::FirSettled + 1; n < 1024; ++n)
        if (run.fir[n] != c.expected[n - dsp::fir::DemoDelay]) ++wrong;
    std::snprintf(what, sizeof what, "(simulation) %s: the demo's FIR results match the expected ones", when);
    check(wrong == 0, what);

    // The FFT window is FIR results 128 to 383. The board's bin i is bin i + 1, and the software port gives bins in order.
    dsp::setOwner(bus, dsp::Owner::Linux);
    std::vector<std::int16_t> window(run.fir.begin() + 128, run.fir.begin() + 128 + 256), re(256), im(256);
    const bool done = dsp::fft::transform(bus, window.data(), re.data(), im.data());
    std::size_t differing = 0;
    for (std::size_t i = 0; done && i < 256; ++i)
        if (run.fftRe[i] != re[(i + 1) % 256] || run.fftIm[i] != im[(i + 1) % 256]) ++differing;
    std::snprintf(what, sizeof what, "(simulation) %s: the demo's FFT bins match the software port's", when);
    check(done && differing == 0, what);
    dsp::setOwner(bus, dsp::Owner::An5165);
}

}  // namespace

int main(int argc, char **argv)
{
    Verilated::commandArgs(argc, argv);
    Vdsp_sim_top top;
    SimBus bus(top);

    dsp::TestOptions options;
    if (argc > 1) options.vectorFile = argv[1];
    dsp::Vectors vectors;
    const bool haveVectors = !options.vectorFile.empty() && dsp::loadVectors(options.vectorFile, vectors);

    // After reset the demo's logic owns the cores and speaks its protocol.
    check(dsp::owner(bus) == dsp::Owner::An5165 && !bus.softwareOwns(), "(simulation) the demo owns the cores after reset");
    check(demoConnects(bus), "(simulation) the demo answers its connect byte");
    if (haveVectors) {
        const dsp::FirCase &c = vectors.fir[0];
        checkDemoRun(bus, demoRun(bus, c.coefficients.data(), c.samples.data()), c, "after reset");
    }

    // The software port's tests, which are the ones that the board runs.
    failures += dsp::runTests(bus, options);

    // The demo's logic restarts clean after software has used the cores, and the pin that the design uses for the UART's multiplexer follows.
    check(dsp::owner(bus) == dsp::Owner::An5165 && !bus.softwareOwns(), "(simulation) the demo owns the cores again");
    check(demoConnects(bus), "(simulation) the demo answers its connect byte after software used the cores");
    if (haveVectors) {
        const dsp::FirCase &c = vectors.fir[1];
        checkDemoRun(bus, demoRun(bus, c.coefficients.data(), c.samples.data()), c, "after software used the cores");
    }

    // The interrupt pin follows the FIR's watermark.
    dsp::setOwner(bus, dsp::Owner::Linux);
    check(bus.softwareOwns(), "(simulation) the owner pin shows software");
    const std::int16_t noCoefficients[dsp::NumCoefficients] = {};
    dsp::fir::flush(bus);
    (void)dsp::fir::loadCoefficients(bus, noCoefficients);
    dsp::fir::setOutWatermark(bus, 3);
    dsp::fir::enableInterrupts(bus, dsp::irq::OutWatermark);
    check(!bus.irqPin(), "(simulation) the interrupt pin is low with no results");
    std::int16_t samples[4 + dsp::fir::Latency] = {};
    for (std::size_t i = 0; i < 4 + dsp::fir::Latency; ++i) samples[i] = static_cast<std::int16_t>(5 + i);
    std::int16_t got[4];
    dsp::fir::run(bus, true);
    dsp::fir::pushSamples(bus, samples, 4 + dsp::fir::Latency);
    bus.run(40);
    check(bus.irqPin(), "(simulation) the interrupt pin rises at the watermark");
    dsp::fir::pullResults(bus, got, 4);
    bus.run(8);
    check(!bus.irqPin(), "(simulation) and falls when the results are read");
    dsp::fir::enableInterrupts(bus, 0);
    dsp::setOwner(bus, dsp::Owner::An5165);
    check(!bus.softwareOwns(), "(simulation) the owner pin shows the demo");

    std::printf("%d simulation checks, %d failures in all\n", checks, failures);
    return failures == 0 ? 0 : 1;
}
