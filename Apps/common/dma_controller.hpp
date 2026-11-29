// dma_controller.hpp: the fabric DMA controller (CoreAXI4DMAController at 0x6001_0000, /dev/uio1) as a class: arm a descriptor, start some, wait for its interrupt.
// Board/Peripherals.md describes the controller, and Apps/dsp/README.md the rules that its transfers into the DSP window follow.

#pragma once

#include <cstdint>
#include <cstdio>
#include <ctime>

#include <fcntl.h>
#include <poll.h>
#include <sys/mman.h>
#include <unistd.h>

class DmaController {
public:
    static constexpr unsigned NumDescriptors = 4;
    static constexpr std::uint32_t MaxBytes = 4096;

    explicit DmaController(const char *path)
    {
        fd_ = ::open(path, O_RDWR | O_SYNC);
        if (fd_ < 0) return;
        void *map = ::mmap(nullptr, 0x1000, PROT_READ | PROT_WRITE, MAP_SHARED, fd_, 0);
        if (map == MAP_FAILED) return;
        regs_ = static_cast<volatile std::uint32_t *>(map);
        regs_[RegInt0Mask / 4] = 0xF;   // without the mask, the controller stops after one copy
    }
    bool ok() const { return regs_ != nullptr; }

    // Loads descriptor d with one incrementing copy of bytes (a multiple of 4, at most MaxBytes), and marks it valid. It does not start it.
    void arm(unsigned d, std::uint32_t source, std::uint32_t destination, std::uint32_t bytes)
    {
        volatile std::uint32_t *desc = regs_ + (RegDesc0 + d * RegDescStride) / 4;
        desc[1] = bytes;
        desc[2] = source;
        desc[3] = destination;
        desc[4] = 0;
        desc[0] = Armed;
    }

    // Starts the descriptors whose bits are set in mask.
    void start(std::uint32_t mask) { regs_[RegStart / 4] = mask; }

    // Waits up to ms milliseconds for an interrupt and returns whether one came.
    bool waitEvent(int ms)
    {
        pollfd p{fd_, POLLIN, 0};
        if (::poll(&p, 1, ms) <= 0) return false;
        std::uint32_t events;
        return ::read(fd_, &events, 4) == 4;
    }

    // Returns the error bits (status bits 1 and 2) of the controller and clears them: the kernel's handler clears only the completion bit.
    std::uint32_t errors()
    {
        const std::uint32_t status = regs_[RegInt0Status / 4] & 0xE;
        if (status) regs_[RegInt0Clear / 4] = status;
        return status;
    }

    // Runs one copy on descriptor 0 and waits for its interrupt. Returns the time it took in microseconds, or a negative number on an error.
    double copy(std::uint32_t source, std::uint32_t destination, std::uint32_t bytes)
    {
        arm(0, source, destination, bytes);
        timespec t0, t1;
        clock_gettime(CLOCK_MONOTONIC, &t0);
        start(1);
        if (!waitEvent(2000)) {
            std::printf("  no interrupt within 2 s: status %08x\n", regs_[RegInt0Status / 4]);
            return -1;
        }
        clock_gettime(CLOCK_MONOTONIC, &t1);
        const std::uint32_t bits = errors();
        if (bits) {
            std::printf("  error event: status %08x\n", bits);
            return -1;
        }
        return (t1.tv_sec - t0.tv_sec) * 1e6 + (t1.tv_nsec - t0.tv_nsec) * 1e-3;
    }

private:
    static constexpr std::uint32_t RegStart = 0x04, RegInt0Status = 0x10, RegInt0Mask = 0x14, RegInt0Clear = 0x18, RegDesc0 = 0x60, RegDescStride = 0x20;
    // DESCRIPTOR_VALID, DEST_DATA_READY, SOURCE_DATA_VALID, INTR_ON_PROCESS, and incrementing destination and source.
    static constexpr std::uint32_t Armed = (1u << 15) | (1u << 14) | (1u << 13) | (1u << 12) | (1u << 2) | 1u;

    int fd_ = -1;
    volatile std::uint32_t *regs_ = nullptr;
};
