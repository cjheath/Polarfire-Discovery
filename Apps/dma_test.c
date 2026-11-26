// dma_test.c makes the fabric DMA controller (CoreAXI4DMAController, /dev/uio1) copy a buffer between non-cached DDR
// and the fabric RAM (/dev/uio0), and compares the data.
//
//   dma_test to-fabric [count]     copy DDR -> fabric RAM, count times (default 1)
//   dma_test from-fabric [count]   copy fabric RAM -> DDR, count times (default 1)
#include <fcntl.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <time.h>
#include <unistd.h>

enum {
  RegVersion = 0x00,
  RegStart = 0x04,
  RegInt0Status = 0x10,
  RegInt0Clear = 0x18,
  RegDesc0Config = 0x60,
  RegDesc0Bytes = 0x64,
  RegDesc0Source = 0x68,
  RegDesc0Dest = 0x6C,
  RegDesc0Next = 0x70,
};
// DESCRIPTOR_VALID, DEST_DATA_READY, SOURCE_DATA_VALID, incrementing destination and source.
static const uint32_t DescConfig = (1u << 15) | (1u << 14) | (1u << 13) | (1u << 2) | 1u;
static const uint32_t DdrNonCached = 0xC8000000u;  // physical address of /dev/udmabuf-ddr-nc0
static const uint32_t FabricRam = 0x60000000u;
static const unsigned Bytes = 256;

static volatile uint32_t *dma;

static uint32_t pattern(unsigned run, unsigned i) { return 0xD0000000u | (run << 20) | (i * 0x00010101u & 0xFFFFF); }

// Returns 0 when the controller reports completion.
static int run_copy(uint32_t source, uint32_t dest) {
  dma[RegDesc0Bytes / 4] = Bytes;
  dma[RegDesc0Source / 4] = source;
  dma[RegDesc0Dest / 4] = dest;
  dma[RegDesc0Next / 4] = 0;
  dma[RegDesc0Config / 4] = DescConfig;
  dma[RegStart / 4] = 1;  // start bit 0: descriptor 0
  struct timespec t0, t1;
  clock_gettime(CLOCK_MONOTONIC, &t0);
  uint32_t status;
  double us;
  do {
    status = dma[RegInt0Status / 4];
    clock_gettime(CLOCK_MONOTONIC, &t1);
    us = (t1.tv_sec - t0.tv_sec) * 1e6 + (t1.tv_nsec - t0.tv_nsec) * 1e-3;
  } while (!(status & 0xF) && us < 1e6);
  printf("  status %08x (bit0 complete, bit1 write error, bit2 read error, bit3 invalid descriptor), %.0f us\n", status, us);
  if (status & 0xF) dma[RegInt0Clear / 4] = status & 0xF;  // clear only the events that the status shows
  return (status & 0xF) == 1 ? 0 : 1;
}

int main(int argc, char **argv) {
  if (argc < 2 || (strcmp(argv[1], "to-fabric") && strcmp(argv[1], "from-fabric"))) {
    fprintf(stderr, "usage: %s to-fabric|from-fabric [count]\n", argv[0]);
    return 2;
  }
  int to_fabric = !strcmp(argv[1], "to-fabric");
  unsigned count = argc > 2 ? (unsigned)atoi(argv[2]) : 1;

  int fd_dma = open("/dev/uio1", O_RDWR | O_SYNC);
  int fd_ram = open("/dev/uio0", O_RDWR | O_SYNC);
  int fd_buf = open("/dev/udmabuf-ddr-nc0", O_RDWR | O_SYNC);
  if (fd_dma < 0 || fd_ram < 0 || fd_buf < 0) { perror("open"); return 1; }
  dma = mmap(0, 0x1000, PROT_READ | PROT_WRITE, MAP_SHARED, fd_dma, 0);
  volatile uint32_t *ram = mmap(0, 0x1000, PROT_READ | PROT_WRITE, MAP_SHARED, fd_ram, 0);
  volatile uint32_t *buf = mmap(0, 0x10000, PROT_READ | PROT_WRITE, MAP_SHARED, fd_buf, 0);
  if (dma == MAP_FAILED || ram == MAP_FAILED || buf == MAP_FAILED) { perror("mmap"); return 1; }

  uint32_t version = dma[RegVersion / 4];
  printf("DMA controller version register: %08x (major %u, minor %u, build %u)\n", version, (version >> 16) & 0xFF,
         (version >> 8) & 0xFF, version & 0xFF);

  unsigned words = Bytes / 4, bad = 0;
  for (unsigned run = 0; run < count; run++) {
    volatile uint32_t *src = to_fabric ? buf : ram;
    volatile uint32_t *dst = to_fabric ? ram : buf + 0x1000 / 4;
    for (unsigned i = 0; i < words; i++) { src[i] = pattern(run, i); dst[i] = 0; }
    printf("copy %u: %s, %u bytes\n", run + 1, to_fabric ? "DDR -> fabric RAM" : "fabric RAM -> DDR", Bytes);
    bad += run_copy(to_fabric ? DdrNonCached : FabricRam, to_fabric ? FabricRam : DdrNonCached + 0x1000);
    unsigned mismatches = 0;
    for (unsigned i = 0; i < words; i++)
      if (dst[i] != pattern(run, i)) mismatches++;
    printf("  data check: %u mismatches\n", mismatches);
    bad += mismatches != 0;
  }
  printf(bad ? "FAILED\n" : "passed\n");
  return bad != 0;
}
