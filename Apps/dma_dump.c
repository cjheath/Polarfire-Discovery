#include <fcntl.h>
#include <stdint.h>
#include <stdio.h>
#include <sys/mman.h>
int main(void) {
  int fd = open("/dev/uio1", O_RDWR | O_SYNC);
  volatile uint32_t *r = mmap(0, 0x1000, PROT_READ | PROT_WRITE, MAP_SHARED, fd, 0);
  for (unsigned o = 0; o < 0x80; o += 4) printf("%03x: %08x%s", o, r[o / 4], (o % 16 == 12) ? "\n" : "  ");
  return 0;
}
