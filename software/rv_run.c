// rv_run: loads a RISC-V binary into the PicoRV32 on the F2 FPGA, runs it,
// and checks the results block. Same sequence as verif/tb_rv_soc.sv.
//
//   sudo ./rv_run fw.bin [slot]

#include <stdio.h>
#include <stdlib.h>
#include <stdint.h>
#include <string.h>
#include <time.h>
#include <fpga_pci.h>
#include <fpga_mgmt.h>

#define REG_CTRL    0x00
#define REG_STATUS  0x04
#define REG_RESULT  0x08
#define REG_CYCLES  0x0C
#define REG_ID      0x10
#define REG_SCRATCH 0x14
#define RAM_BASE    0x10000
#define RAM_SIZE    0x10000
#define OUT_BASE    (RAM_BASE + 0xE000)

static pci_bar_handle_t bar = PCI_BAR_HANDLE_INIT;
static int errors;

static uint32_t rd(uint64_t a)
{
  uint32_t v = 0;
  if (fpga_pci_peek(bar, a, &v)) { fprintf(stderr, "peek 0x%lx failed\n", (unsigned long)a); exit(1); }
  return v;
}

static void wr(uint64_t a, uint32_t v)
{
  if (fpga_pci_poke(bar, a, v)) { fprintf(stderr, "poke 0x%lx failed\n", (unsigned long)a); exit(1); }
}

static void check(const char *name, uint32_t got, uint32_t want)
{
  if (got == want) printf("  PASS  %-14s = %u (0x%08x)\n", name, got, got);
  else { printf("  FAIL  %-14s = 0x%08x, expected 0x%08x\n", name, got, want); errors++; }
}

static double now(void)
{
  struct timespec t;
  clock_gettime(CLOCK_MONOTONIC, &t);
  return t.tv_sec + t.tv_nsec / 1e9;
}

int main(int argc, char **argv)
{
  if (argc < 2) { fprintf(stderr, "usage: %s fw.bin [slot]\n", argv[0]); return 2; }
  int slot = argc > 2 ? atoi(argv[2]) : 0;

  FILE *f = fopen(argv[1], "rb");
  if (!f) { perror(argv[1]); return 1; }
  static uint8_t img[RAM_SIZE];
  size_t n = fread(img, 1, sizeof img, f);
  fclose(f);
  if (n == 0 || n > 0xE000) { fprintf(stderr, "bad image size %zu\n", n); return 1; }

  if (fpga_mgmt_init() || fpga_pci_attach(slot, FPGA_APP_PF, APP_PF_BAR0, 0, &bar)) {
    fprintf(stderr, "cannot attach to slot %d (is the AFI loaded? run with sudo)\n", slot);
    return 1;
  }

  printf("Register checks:\n");
  check("ID", rd(REG_ID), 0x52563332);
  wr(REG_SCRATCH, 0xCAFEF00D);
  check("SCRATCH", rd(REG_SCRATCH), 0xCAFEF00D);

  printf("Loading %zu bytes into FPGA RAM...\n", n);
  wr(REG_CTRL, 0);
  double t = now();
  for (size_t i = 0; i < n; i += 4) {
    uint32_t w = 0;
    memcpy(&w, img + i, n - i < 4 ? n - i : 4);
    wr(RAM_BASE + i, w);
  }
  for (uint32_t a = 0; a < 0x100; a += 4) wr(OUT_BASE + a, 0);
  printf("  done in %.1f ms\n", (now() - t) * 1e3);
  int bad = 0;
  for (size_t i = 0; i < n; i += 4) {
    uint32_t w = 0;
    memcpy(&w, img + i, n - i < 4 ? n - i : 4);
    bad += rd(RAM_BASE + i) != w;
  }
  check("RAM verify errs", bad, 0);

  printf("Running CPU...\n");
  wr(REG_CTRL, 1);
  uint32_t st = 0;
  t = now();
  while (!(st & 6) && now() - t < 2.0) st = rd(REG_STATUS);
  double wall = now() - t;
  printf("  STATUS = 0x%x (run=%u done=%u trap=%u) after %.3f ms wall time\n",
         st, st & 1, (st >> 1) & 1, (st >> 2) & 1, wall * 1e3);
  if (!(st & 2) || (st & 4)) { printf("  FAIL  CPU did not finish cleanly\n"); errors++; }

  check("RESULT", rd(REG_RESULT), 5050);
  uint32_t cyc = rd(REG_CYCLES);
  printf("  CYCLES = %u (%.1f us at 250 MHz)\n", cyc, cyc / 250.0);

  wr(REG_CTRL, 0);
  printf("Results block:\n");
  check("magic", rd(OUT_BASE + 0), 0x52564F4B);
  check("sum 1..100", rd(OUT_BASE + 4), 5050);
  check("primes < 1000", rd(OUT_BASE + 8), 168);
  check("fib(20)", rd(OUT_BASE + 12), 6765);
  check("12345*6789", rd(OUT_BASE + 16), 83810205);
  check("1000000/7", rd(OUT_BASE + 20), 142857);
  printf("  checks took %u CPU cycles\n", rd(OUT_BASE + 24));
  char msg[65] = {0};
  for (int i = 0; i < 16; i++) { uint32_t w = rd(OUT_BASE + 28 + 4 * i); memcpy(msg + 4 * i, &w, 4); }
  printf("  msg: \"%s\"\n", msg);

  fpga_pci_detach(bar);
  printf(errors ? "\n%d CHECK(S) FAILED\n" : "\nALL CHECKS PASSED\n", errors);
  return errors ? 1 : 0;
}
