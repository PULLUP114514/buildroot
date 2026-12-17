/* Read-only digital timing probe for the ePass HSD/Laowu DDMA dual display. */
#define _POSIX_C_SOURCE 200809L
#include <arpa/inet.h>
#include <fcntl.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <time.h>
#include <unistd.h>

#define TCON_NODE "/proc/device-tree/soc/lcd-controller@1c0c000"
#define TCON_BASE 0x01c0c000
#define TCON_SIZE 0x1000
#define TCON1_CTL (0x090 / 4)
#define TCON_DEBUG (0x0fc / 4)
#define FIELD_POL (1u << 28)
#define LINE_MASK 0x1fffu
#define SAMPLES 50

/* A DT compatible list starts with the most specific NUL-terminated ID. */
static bool MatchFile(const char *path, const void *value, size_t size, bool prefix)
{
	char buf[64];
	int fd = open(path, O_RDONLY);
	if (fd < 0)
		return false;
	ssize_t n = read(fd, buf, sizeof(buf));
	close(fd);
	return n >= (ssize_t)size && (prefix || n == (ssize_t)size) &&
	       !memcmp(buf, value, size);
}

static bool IsDualEpass(void)
{
	const char board[] = "rhodesisland,electric-pass";
	const char tcon[] = "allwinner,suniv-f1c100s-tcon";
	const char lcd[] = "suniv-ddma\n", tv[] = "epass-tv\n";
	const uint32_t reg[] = { htonl(TCON_BASE), htonl(TCON_SIZE) };

	return MatchFile("/proc/device-tree/compatible", board, sizeof(board), true) &&
	       MatchFile(TCON_NODE "/compatible", tcon, sizeof(tcon), true) &&
	       MatchFile(TCON_NODE "/reg", reg, sizeof(reg), false) &&
	       access(TCON_NODE "/srgn,dual-display", F_OK) == 0 &&
	       MatchFile("/sys/class/graphics/fb0/name", lcd, sizeof(lcd) - 1, false) &&
	       MatchFile("/sys/class/graphics/fb1/name", tv, sizeof(tv) - 1, false);
}

struct Timing {
	uint32_t previous, highest, field_ns[SAMPLES], line_ns[SAMPLES];
	unsigned fields, lines;
	uint64_t edge, start;
};

static void Sample(struct Timing *s, uint32_t debug, uint64_t now)
{
	unsigned y = debug & LINE_MASK, prev = s->previous & LINE_MASK;
	if (y > s->highest)
		s->highest = y;
	if ((debug ^ s->previous) & FIELD_POL) {
		if (s->edge && s->fields < SAMPLES)
			s->field_ns[s->fields++] = now - s->edge;
		s->edge = now;
		s->start = 0;
	}
	/* A missed endpoint must not extend a 200-line interval into another field. */
	if (y < prev)
		s->start = 0;
	if (y == 35 && prev != y)
		s->start = now;
	if (y == 235 && prev != y && s->start && s->lines < SAMPLES) {
		s->line_ns[s->lines++] = (now - s->start) / 200;
		s->start = 0;
	}
	s->previous = debug;
}

static int Compare(const void *a, const void *b)
{
	uint32_t x = *(const uint32_t *)a, y = *(const uint32_t *)b;
	return (x > y) - (x < y);
}

static uint32_t Median(uint32_t *values, unsigned count)
{
	qsort(values, count, sizeof(*values), Compare);
	return ((uint64_t)values[(count - 1) / 2] + values[count / 2]) / 2;
}

static int Measure(const volatile uint32_t *tcon)
{
	uint32_t ctl = tcon[TCON1_CTL], required = (1u << 31) | (1u << 20);
	if ((ctl & required) != required) {
		fprintf(stderr, "TCON1 %08x: interlaced output disabled\n", ctl);
		return 1;
	}
	struct Timing s = { .previous = tcon[TCON_DEBUG] };
	s.highest = s.previous & LINE_MASK;
	uint64_t end = 0;
	while (s.fields < SAMPLES) {
		struct timespec ts;
		if (clock_gettime(CLOCK_MONOTONIC, &ts)) {
			perror("clock_gettime");
			return 1;
		}
		uint64_t now = ts.tv_sec * 1000000000ULL + ts.tv_nsec;
		if (!end)
			end = now + 2000000000ULL;
		if (now >= end)
			break;
		Sample(&s, tcon[TCON_DEBUG], now);
	}
	printf("TCON1 %08x last %08x highest_line %u\n", ctl, s.previous, s.highest);
	if (!s.fields || !s.lines) {
		fprintf(stderr, "Insufficient samples: %u fields, %u lines\n", s.fields, s.lines);
		return 1;
	}
	printf("median_field_us %u (%u samples) median_line_ns %u (%u samples)\n",
	       Median(s.field_ns, s.fields) / 1000, s.fields,
	       Median(s.line_ns, s.lines), s.lines);
	return 0;
}

int main(int argc, char **argv)
{
	if (argc != 1) {
		fprintf(stderr, "Usage: %s\n", argv[0]);
		return 2;
	}
	if (!IsDualEpass()) {
		fputs("Requires ePass HSD/Laowu dual display (fb0 suniv-ddma, fb1 epass-tv)\n", stderr);
		return 1;
	}
	int fd = open("/dev/mem", O_RDONLY | O_SYNC);
	if (fd < 0) {
		perror("/dev/mem");
		return 1;
	}
	void *mapping = mmap(NULL, TCON_SIZE, PROT_READ, MAP_SHARED, fd, TCON_BASE);
	if (mapping == MAP_FAILED) {
		perror("mmap TCON");
		close(fd);
		return 1;
	}
	close(fd);
	int result = Measure(mapping);
	munmap(mapping, TCON_SIZE);
	return result;
}
