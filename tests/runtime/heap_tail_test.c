/* Only heap blocks that files are read into get memory after their end. */
#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>

#include "gwin.h"
#include "plat.h"
#include "runtime.h"

#define SIZE 43000u
#define TAIL 0x4000u
#define BLOCKS 2000

void rt_log(const char *fmt, ...)
{
	va_list args;

	va_start(args, fmt);
	vfprintf(stderr, fmt, args);
	va_end(args);
}

static void check(int ok, const char *what)
{
	printf("%s: %s\n", ok ? "ok" : "FAIL", what);
	if (!ok)
		exit(1);
}

static int tail_reads_zero(uint32_t p, uint32_t size)
{
	for (uint32_t i = 0; i < TAIL; ++i)
		if (!gwin_is_committed(p + size + i) || rd8(p + size + i))
			return 0;
	return 1;
}

static uint64_t committed(void)
{
	GwinStats s;

	gwin_stats(&s);
	return s.committed;
}

int main(void)
{
	static uint32_t blocks[BLOCKS];

	check(gwin_init(), "window reserved");

	uint32_t p = gheap_alloc(SIZE, 0);

	check(p && !gwin_is_committed(p + SIZE + TAIL - 1),
	      "a plain block has no tail");
	gheap_file_buffer(p + 40000);
	check(tail_reads_zero(p, SIZE), "a file buffer has a zero tail");

	p = gheap_realloc(p, SIZE + 5000, 1, 1);
	check(p && tail_reads_zero(p, SIZE + 5000),
	      "the tail follows a block grown in place");
	p = gheap_realloc(p, SIZE * 8, 1, 0);
	check(p && tail_reads_zero(p, SIZE * 8),
	      "the tail follows a block that moves");
	gheap_free(p);

	p = gheap_alloc(0x90000, 0);
	gheap_file_buffer(p + 0x8FFFF);
	check(p && tail_reads_zero(p, 0x90000),
	      "a read into the block's last granule finds it");
	gheap_free(p);

	uint64_t before = committed();

	p = gheap_alloc(100, 0);
	gheap_file_buffer(p);
	gheap_file_buffer(0x10);
	gheap_free(p);
	check(committed() - before <= 0x40000,
	      "other addresses are left alone");

	before = committed();
	for (int i = 0; i < BLOCKS; ++i)
		blocks[i] = gheap_alloc(SIZE, 0);
	printf("%d blocks of %u bytes: %.1f MB committed\n", BLOCKS, SIZE,
	       (double)(committed() - before) / (1 << 20));
	check(committed() - before == BLOCKS * 0xB000ull,
	      "plain blocks commit only their own pages");
	for (int i = 0; i < BLOCKS; ++i)
		gheap_free(blocks[i]);
	check(committed() == before, "freeing gives it all back");
	puts("heap_tail_test: ok");
	return 0;
}
