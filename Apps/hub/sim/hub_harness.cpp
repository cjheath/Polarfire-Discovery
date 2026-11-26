// hub_harness.cpp runs the hub's C++ tests (../hub_tests.hpp) on the hub's HDL, in a Verilator model. The tests are the ones that
// hub_test.cpp runs on the board, with a SimBus in place of the UioBus, so the same code is checked against the model first. After
// them come checks that need an input to change, which the board can do only with a person: the DIP switches and the buttons.
//
//   Vhub_sim_top        exit status 0 when every check passes

#include <cstdint>
#include <cstdio>

#include "Vhub_sim_top.h"
#include "verilated.h"

#include "../hub_tests.hpp"

// A bus that drives the APB signals of the model. It also has what hub_tests.hpp needs of a bus for interrupts, and it models the
// UIO device's rule that an interrupt that has fired stays off until enableInterrupt().
class SimBus {
public:
    static constexpr std::uint32_t ClockHz = 10'000'000;

    explicit SimBus(Vhub_sim_top &top) : top_(top)
    {
        top_.psel_i = 0;
        top_.penable_i = 0;
        top_.pwrite_i = 0;
        top_.paddr_i = 0;
        top_.pwdata_i = 0;
        top_.dip_on_i = 0;
        top_.buttons_pressed_i = 0;
        top_.buttons_press_i = 0;
        top_.rst_ni = 0;
        run(4);
        top_.rst_ni = 1;
        run(2);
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

    bool waitInterrupt(int timeoutMs)
    {
        const std::uint64_t limit = static_cast<std::uint64_t>(timeoutMs) * ClockHz / 1000;
        for (std::uint64_t i = 0; i < limit; ++i) {
            low();
            const bool irq = top_.irq_o;
            high();
            if (armed_ && irq) {
                armed_ = false;
                return true;
            }
        }
        return false;
    }

    void enableInterrupt() { armed_ = true; }

    // Idle clocks.
    void run(unsigned cycles)
    {
        for (unsigned i = 0; i < cycles; ++i) {
            low();
            high();
        }
    }

    void setDip(std::uint8_t on) { top_.dip_on_i = on; }
    void setButtons(std::uint8_t pressed) { top_.buttons_pressed_i = pressed; }

    // One clock of the debouncer's press pulse, for the buttons in the mask.
    void pulsePress(std::uint8_t mask)
    {
        top_.buttons_press_i = mask;
        run(1);
        top_.buttons_press_i = 0;
    }

    // The access phase of an APB transfer is read just before the clock edge that ends it, which is when the registers update.
    void access(std::uint32_t offset, bool write, std::uint32_t value, std::uint32_t *data)
    {
        top_.paddr_i = offset;
        top_.pwrite_i = write;
        top_.pwdata_i = value;
        top_.psel_i = 1;
        top_.penable_i = 0;
        low();
        high();
        top_.penable_i = 1;
        low();
        *data = top_.prdata_o;
        high();
        top_.psel_i = 0;
        top_.penable_i = 0;
        top_.pwrite_i = 0;
    }

private:
    void low()
    {
        top_.clk_i = 0;
        top_.eval();
    }
    void high()
    {
        top_.clk_i = 1;
        top_.eval();
    }

    Vhub_sim_top &top_;
    bool armed_ = true;
};

int main(int argc, char **argv)
{
    Verilated::commandArgs(argc, argv);
    Vhub_sim_top top;
    SimBus bus(top);

    hub::TestOptions options;
    int failures = hub::runTests(bus, options);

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

    // The DIP switches follow the inputs, and a change sets DIP_CHANGED and raises an interrupt when it is enabled.
    hub::clearStatus(bus, hub::irq::All);
    hub::enableInterrupts(bus, hub::irq::DipChanged);
    bus.enableInterrupt();
    bus.setDip(0xA5);
    check(bus.waitInterrupt(1), "(simulation) a DIP switch change raises the interrupt");
    check(hub::dip(bus) == 0xA5, "(simulation) the DIP register shows the switches");
    check((hub::status(bus) & hub::irq::DipChanged) != 0, "(simulation) DIP_CHANGED is set");
    hub::clearStatus(bus, hub::irq::DipChanged);
    bus.run(4);
    check((hub::status(bus) & hub::irq::DipChanged) == 0, "(simulation) DIP_CHANGED clears");

    // The buttons: the level shows in BUTTONS, and a press sets its own bit and raises the interrupt.
    bus.setButtons(0b01);
    bus.run(2);
    check(hub::buttons(bus) == 0b01, "(simulation) the BUTTONS register shows the pressed button");
    hub::enableInterrupts(bus, hub::irq::Button1);
    bus.enableInterrupt();
    bus.pulsePress(0b10);
    check(bus.waitInterrupt(1), "(simulation) a button press raises the interrupt");
    check((hub::status(bus) & hub::irq::Button1) != 0, "(simulation) BUTTON1 is set");
    check((hub::status(bus) & hub::irq::Button0) == 0, "(simulation) BUTTON0 stays clear");
    hub::clearStatus(bus, hub::irq::All);
    hub::enableInterrupts(bus, 0);

    std::printf("%d simulation checks, %d failures in all\n", checks, failures);
    return failures == 0 ? 0 : 1;
}
