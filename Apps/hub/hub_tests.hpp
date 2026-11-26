// hub_tests.hpp: the tests of the hub, as a function that works on any bus (see hub.hpp). The board program hub_test.cpp runs them on
// the real hub through a UioBus, and the simulation harness runs the same ones on the HDL model. A bus used here also has
// bool waitInterrupt(int timeoutMs) and void enableInterrupt().
//
// The tests use stdio for their messages. The library headers (hub.hpp, uio_bus.hpp) do not.

#pragma once

#include <cstdint>
#include <cstdio>

#include "hub.hpp"

namespace hub {

struct TestOptions {
    bool interactive = false;   // ask you to flip a DIP switch and press a button, and wait for the events
    int waitMs = 1000;          // how long to wait for an interrupt
};

// Waits for an interrupt that has one of the events in mask set in the hub's status, and returns true when one does. The hub's interrupt is
// a level: while the line is high the kernel has the source masked, and the PLIC keeps a pending bit, so when you enable the interrupt again
// one more arrives with nothing behind it. This skips those, so a test does not take a stale interrupt for an event.
template <class Bus> bool waitEvent(Bus& bus, std::uint32_t mask, int timeoutMs)
{
    for (;;) {
        if (!bus.waitInterrupt(timeoutMs))
            return false;
        if ((status(bus) & mask) != 0)
            return true;
        bus.enableInterrupt();
    }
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
    check(present(bus), "the ID register reads HUB1");
    std::printf("      version %u.%u, counter clock %u Hz\n", version(bus) >> 16, version(bus) & 0xffffu, clockHz(bus));
    const std::uint32_t hz = clockHz(bus);
    check(hz > 1000000u && hz < 1000000000u, "CLOCK_HZ is between 1 MHz and 1 GHz");

    // Scratch registers: walking ones, and no register disturbs another.
    bool walking = true;
    for (unsigned bit = 0; bit < 32; ++bit) {
        setScratch(bus, 0, 1u << bit);
        walking = walking && scratch(bus, 0) == (1u << bit);
    }
    check(walking, "SCRATCH0 holds a walking one");
    for (unsigned i = 0; i < ScratchCount; ++i)
        setScratch(bus, i, 0x11111111u * (i + 1));
    bool independent = true;
    for (unsigned i = 0; i < ScratchCount; ++i)
        independent = independent && scratch(bus, i) == 0x11111111u * (i + 1);
    check(independent, "the four scratch registers are independent");

    // The counter advances.
    const std::uint32_t first = counter(bus);
    const std::uint32_t second = counter(bus);
    check(second != first, "the counter advances between two reads");

    // The one-shot timer interrupt: arm it 10 ms ahead, wait, and see when it fired.
    enableInterrupts(bus, 0);
    clearStatus(bus, irq::All);
    bus.enableInterrupt();
    const std::uint32_t tenMs = hz / 100;
    enableInterrupts(bus, irq::Timer);
    const std::uint32_t armed = counter(bus);   // armTimer() reads the counter again, a few clocks later
    armTimer(bus, tenMs);
    const bool fired = waitEvent(bus, irq::Timer, options.waitMs);
    check(fired, "the timer interrupt arrives");
    if (fired) {
        const std::uint32_t elapsed = counter(bus) - armed;
        std::printf("      fired after %u counts, and %u were asked for\n", elapsed, tenMs);
        check(elapsed >= tenMs, "the timer interrupt does not arrive early");
        check(elapsed < tenMs + hz / 50, "the timer interrupt arrives within 20 ms of the compare");
        check((status(bus) & irq::Timer) != 0, "TIMER is set in the status register");
        clearStatus(bus, irq::Timer);
        bus.enableInterrupt();
        check(!waitEvent(bus, irq::Timer, 100), "the timer does not fire a second time");
    }
    enableInterrupts(bus, 0);

    // DIP switches and buttons: show their levels, and in interactive mode wait for an event of each.
    std::printf("      DIP switches 0x%02x, buttons 0x%x\n", dip(bus) & 0xffu, buttons(bus) & 0x3u);
    if (options.interactive) {
        clearStatus(bus, irq::All);
        enableInterrupts(bus, irq::DipChanged);
        bus.enableInterrupt();
        std::printf("      flip a DIP switch now\n");
        check(waitEvent(bus, irq::DipChanged, 10000), "a DIP switch change raises an interrupt");
        std::printf("      DIP switches 0x%02x\n", dip(bus) & 0xffu);
        clearStatus(bus, irq::DipChanged);
        enableInterrupts(bus, irq::Button0 | irq::Button1);
        bus.enableInterrupt();
        std::printf("      press push button SW1 or SW2 now\n");
        check(waitEvent(bus, irq::Button0 | irq::Button1, 10000), "a button press raises an interrupt");
        clearStatus(bus, irq::All);
        enableInterrupts(bus, 0);
    }

    std::printf("%d checks, %d failed\n", checks, failures);
    return failures;
}

}  // namespace hub
