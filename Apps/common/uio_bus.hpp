// uio_bus.hpp: a bus for the board's Linux: it maps the registers of one fabric block through a UIO device (/dev/uioN) and waits for
// its interrupt. It satisfies the bus described in hub.hpp. It uses POSIX calls and threads, and no stdio, and it never uses poll.
//
// A thread does the blocking read() of the device, which returns when the block's interrupt fires, and wakes waitInterrupt(). The
// kernel keeps the interrupt off after it fires until you call enableInterrupt(), so clear the event in the block first, or it fires
// again at once. Even then, one more interrupt can arrive with no event behind it (the PLIC keeps a pending bit while the source is
// masked and the line is still high), so check the block's own status after a wake-up, as hub::waitEvent() in hub_tests.hpp does.

#pragma once

#include <chrono>
#include <condition_variable>
#include <cstddef>
#include <cstdint>
#include <cstdlib>
#include <cstring>
#include <mutex>
#include <thread>

#include <fcntl.h>
#include <pthread.h>
#include <sys/mman.h>
#include <unistd.h>

class UioBus {
public:
    // Pass FromDevice as the offset to use the one that the kernel reports for the device. UIO maps whole pages, so a register block that
    // starts at 0x40000500 appears in a map at 0x40000000, with an offset of 0x500 (/sys/class/uio/uioN/maps/map0/offset).
    static constexpr std::uint32_t FromDevice = 0xffffffffu;

    // path is the device ("/dev/uio0"), offset is the byte offset of the block's registers inside the first memory map of the
    // device, and bytes is how much of the block to map.
    UioBus(const char *path, std::uint32_t offset, std::size_t bytes)
    {
        if (offset == FromDevice)
            offset = mapOffset(path);
        fd_ = ::open(path, O_RDWR | O_SYNC);
        if (fd_ < 0)
            return;
        void *map = ::mmap(nullptr, bytes + offset, PROT_READ | PROT_WRITE, MAP_SHARED, fd_, 0);
        if (map == MAP_FAILED) {
            ::close(fd_);
            fd_ = -1;
            return;
        }
        map_ = static_cast<volatile std::uint8_t *>(map);
        bytes_ = bytes + offset;
        base_ = map_ + offset;
        reader_ = std::thread([this] { readInterrupts(); });
    }

    // The destructor stops the reader thread, which is blocked in read(), by cancelling it.
    ~UioBus()
    {
        if (reader_.joinable()) {
            ::pthread_cancel(reader_.native_handle());
            reader_.join();
        }
        if (map_)
            ::munmap(const_cast<std::uint8_t *>(map_), bytes_);
        if (fd_ >= 0)
            ::close(fd_);
    }

    UioBus(const UioBus &) = delete;
    UioBus &operator=(const UioBus &) = delete;

    // False when the device did not open or map.
    bool ok() const { return base_ != nullptr; }

    std::uint32_t read(std::uint32_t offset)
    {
        return *reinterpret_cast<volatile std::uint32_t *>(base_ + offset);
    }

    void write(std::uint32_t offset, std::uint32_t value)
    {
        *reinterpret_cast<volatile std::uint32_t *>(base_ + offset) = value;
    }

    // Returns true when an interrupt has fired since the last true result, waiting up to timeoutMs for one, and false when the time runs out.
    bool waitInterrupt(int timeoutMs)
    {
        std::unique_lock<std::mutex> lock(mutex_);
        if (!fired_.wait_for(lock, std::chrono::milliseconds(timeoutMs), [this] { return events_ != seen_; }))
            return false;
        seen_ = events_;
        return true;
    }

    // Allows the next interrupt. Clear the event in the block first.
    void enableInterrupt()
    {
        const std::uint32_t one = 1;
        (void)::write(fd_, &one, sizeof one);
    }

private:
    // The offset of the first memory map of /dev/uioN, from sysfs, or 0 when it cannot be read.
    static std::uint32_t mapOffset(const char *path)
    {
        const char *name = std::strrchr(path, '/');
        name = name ? name + 1 : path;
        if (std::strncmp(name, "uio", 3) != 0)
            return 0;
        char file[96] = "/sys/class/uio/";
        std::strncat(file, name, 20);
        std::strncat(file, "/maps/map0/offset", 40);
        const int fd = ::open(file, O_RDONLY);
        if (fd < 0)
            return 0;
        char text[32] = {0};
        const ssize_t got = ::read(fd, text, sizeof text - 1);
        ::close(fd);
        return got > 0 ? static_cast<std::uint32_t>(std::strtoul(text, nullptr, 0)) : 0;
    }

    void readInterrupts()
    {
        for (;;) {
            std::uint32_t count = 0;
            if (::read(fd_, &count, sizeof count) != static_cast<ssize_t>(sizeof count))
                return;
            {
                std::lock_guard<std::mutex> lock(mutex_);
                ++events_;
            }
            fired_.notify_all();
        }
    }

    int fd_ = -1;
    volatile std::uint8_t *map_ = nullptr;
    volatile std::uint8_t *base_ = nullptr;
    std::size_t bytes_ = 0;

    std::mutex mutex_;
    std::condition_variable fired_;
    std::uint64_t events_ = 0;
    std::uint64_t seen_ = 0;
    std::thread reader_;
};
