// hub.hpp: the registers of the hub, and functions that use them. Nothing here depends on another peripheral.
//
// A bus is any type with these two members, where an offset counts bytes from the start of the hub's register slot:
//
//     std::uint32_t read(std::uint32_t offset);
//     void          write(std::uint32_t offset, std::uint32_t value);
//
// uio_bus.hpp is the bus for the board, and the simulation harness provides another. The hub's wait for an interrupt is
// not here: it belongs to the bus, which owns the file descriptor.

#pragma once

#include <cstdint>

namespace hub {

constexpr std::uint32_t IdValue = 0x48554231;   // "HUB1"
constexpr std::uint32_t SlotBytes = 0x100;      // one CoreAPB3 slot

// Byte offsets of the registers (Lib/rtl/hub_regs.sv documents them).
namespace reg {
constexpr std::uint32_t Id        = 0x00;
constexpr std::uint32_t Version   = 0x04;
constexpr std::uint32_t ClockHz   = 0x08;
constexpr std::uint32_t Scratch0  = 0x0c;     // Scratch1, 2 and 3 follow at 4-byte steps
constexpr std::uint32_t Counter   = 0x1c;
constexpr std::uint32_t Compare   = 0x20;
constexpr std::uint32_t Dip       = 0x24;
constexpr std::uint32_t Buttons   = 0x28;
constexpr std::uint32_t Status    = 0x2c;
constexpr std::uint32_t Enable    = 0x30;
}  // namespace reg

// Bits of the Status and Enable registers.
namespace irq {
constexpr std::uint32_t Timer      = 1u << 0;
constexpr std::uint32_t DipChanged = 1u << 1;
constexpr std::uint32_t Button0    = 1u << 2;
constexpr std::uint32_t Button1    = 1u << 3;
constexpr std::uint32_t All        = Timer | DipChanged | Button0 | Button1;
}  // namespace irq

constexpr unsigned ScratchCount = 4;

template <class Bus> std::uint32_t id(Bus& bus)      { return bus.read(reg::Id); }
template <class Bus> bool present(Bus& bus)          { return id(bus) == IdValue; }
template <class Bus> std::uint32_t version(Bus& bus) { return bus.read(reg::Version); }
template <class Bus> std::uint32_t clockHz(Bus& bus) { return bus.read(reg::ClockHz); }

// The counter counts clockHz() times a second.
template <class Bus> std::uint32_t counter(Bus& bus) { return bus.read(reg::Counter); }

template <class Bus> std::uint32_t scratch(Bus& bus, unsigned index)
{
    return bus.read(reg::Scratch0 + 4 * index);
}

template <class Bus> void setScratch(Bus& bus, unsigned index, std::uint32_t value)
{
    bus.write(reg::Scratch0 + 4 * index, value);
}

// Arms the one-shot timer to fire this many counts from now.
template <class Bus> void armTimer(Bus& bus, std::uint32_t counts)
{
    bus.write(reg::Compare, counter(bus) + counts);
}

template <class Bus> std::uint32_t dip(Bus& bus)     { return bus.read(reg::Dip); }
template <class Bus> std::uint32_t buttons(Bus& bus) { return bus.read(reg::Buttons); }

// The events that have happened, as irq:: bits, and a way to clear some of them.
template <class Bus> std::uint32_t status(Bus& bus)  { return bus.read(reg::Status); }
template <class Bus> void clearStatus(Bus& bus, std::uint32_t mask) { bus.write(reg::Status, mask); }

// Chooses which events drive the interrupt line.
template <class Bus> void enableInterrupts(Bus& bus, std::uint32_t mask) { bus.write(reg::Enable, mask); }

}  // namespace hub
