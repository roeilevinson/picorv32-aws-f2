// Test program for rv_soc. Runs a few checks with known answers, stores them in the
// results block at 0xE000 for the host to read, then signals DONE.

#include <stdint.h>

#define MMIO_RESULT (*(volatile uint32_t *)0x10000000)
#define MMIO_DONE   (*(volatile uint32_t *)0x10000004)
#define MMIO_CYCLES (*(volatile uint32_t *)0x10000008)

struct results {
  uint32_t magic;      // 0x5256_4F4B "RVOK"
  uint32_t sum_1_100;  // 5050
  uint32_t primes;     // primes below 1000: 168
  uint32_t fib20;      // 6765
  uint32_t mul;        // 12345 * 6789 = 83810205
  uint32_t div;        // 1000000 / 7 = 142857
  uint32_t cycles;     // cycles spent in the checks
  char     msg[64];
};

#define OUT ((volatile struct results *)0xE000)

static uint32_t is_prime(uint32_t n)
{
  if (n < 2) return 0;
  for (uint32_t d = 2; d * d <= n; d++)
    if (n % d == 0) return 0;
  return 1;
}

static void put_msg(const char *s)
{
  int i = 0;
  for (; s[i] && i < 63; i++) OUT->msg[i] = s[i];
  OUT->msg[i] = 0;
}

int main(void)
{
  // Operands go through volatile so the compiler cannot fold the math away
  volatile uint32_t a = 12345, b = 6789, n = 1000000, q = 7;
  uint32_t t0 = MMIO_CYCLES;

  uint32_t sum = 0;
  for (uint32_t i = 1; i <= 100; i++) sum += i;

  uint32_t primes = 0;
  for (uint32_t i = 0; i < 1000; i++) primes += is_prime(i);

  uint32_t f0 = 0, f1 = 1;
  for (int i = 0; i < 20; i++) { uint32_t t = f0 + f1; f0 = f1; f1 = t; }

  OUT->sum_1_100 = sum;
  OUT->primes    = primes;
  OUT->fib20     = f0;
  OUT->mul       = a * b;
  OUT->div       = n / q;
  OUT->cycles    = MMIO_CYCLES - t0;
  put_msg("Hello from PicoRV32 on AWS F2!");
  OUT->magic     = 0x52564F4B;

  MMIO_RESULT = sum;
  MMIO_DONE = 1;
  return 0;
}
