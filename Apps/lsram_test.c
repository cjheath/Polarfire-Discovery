// lsram_test.c writes patterns to the fabric RAM that /dev/uio0 maps, reads them back, and times the accesses.
#include <fcntl.h>
#include <stdint.h>
#include <stdio.h>
#include <sys/mman.h>
#include <time.h>
#include <unistd.h>

static double seconds(void) {
  struct timespec t;
  clock_gettime(CLOCK_MONOTONIC, &t);
  return t.tv_sec + t.tv_nsec * 1e-9;
}

int main(int argc, char **argv) {
  const char *dev = argc > 1 ? argv[1] : "/dev/uio0";
  const unsigned words = 1024;  // the 4 KB window
  int fd = open(dev, O_RDWR | O_SYNC);
  if (fd < 0) { perror(dev); return 1; }
  volatile uint32_t *ram = mmap(0, words * 4, PROT_READ | PROT_WRITE, MAP_SHARED, fd, 0);
  if (ram == MAP_FAILED) { perror("mmap"); return 1; }

  unsigned bad = 0;
  for (unsigned pass = 0; pass < 4; pass++) {
    static const uint32_t seed[4] = {0x00000000, 0xFFFFFFFF, 0xA5A5A5A5, 0x12345678};
    for (unsigned i = 0; i < words; i++) ram[i] = seed[pass] ^ (pass == 3 ? i * 0x01010101u : 0);
    for (unsigned i = 0; i < words; i++) {
      uint32_t want = seed[pass] ^ (pass == 3 ? i * 0x01010101u : 0);
      uint32_t got = ram[i];
      if (got != want) {
        if (bad < 5) printf("pass %u word %u: wrote %08x, read %08x\n", pass, i, want, got);
        bad++;
      }
    }
  }
  printf("pattern test: %u mismatches in 4 passes of %u words\n", bad, words);

  const unsigned reps = 2000;
  double t0 = seconds();
  for (unsigned r = 0; r < reps; r++)
    for (unsigned i = 0; i < words; i++) ram[i] = i + r;
  double t1 = seconds();
  uint32_t sink = 0;
  for (unsigned r = 0; r < reps; r++)
    for (unsigned i = 0; i < words; i++) sink += ram[i];
  double t2 = seconds();
  double mb = (double)reps * words * 4 / 1e6;
  printf("32-bit writes: %.1f MB/s, reads: %.1f MB/s (checksum %08x)\n", mb / (t1 - t0), mb / (t2 - t1), sink);
  return bad != 0;
}
