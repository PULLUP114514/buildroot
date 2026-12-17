#!/bin/sh
# Run the probe against temporary DT/sysfs files and a simulated TCON clock.
set -eu
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
src=$(dirname "$0")/../tools/tv-timing.c
sed 's|"/proc/|"proc/|g; s|"/sys/|"sys/|g; s|"/dev/|"dev/|g' "$src" > "$work/tv-timing.c"
cat > "$work/test.c" <<'C'
#define _POSIX_C_SOURCE 200809L
#include <assert.h>
#include <time.h>
static int TestClock(clockid_t id, struct timespec *ts);
#define clock_gettime TestClock
#define main BoardMain
#include "tv-timing.c"
#undef main

static uint32_t regs[TCON_SIZE / 4], elapsed;
static bool stalled;

/* Sample each line twice. Alternate 313 and 312 lines per field. */
static int TestClock(clockid_t id, struct timespec *ts)
{
	assert(id == CLOCK_MONOTONIC && elapsed <= 2000000000u);
	ts->tv_sec = 100 + elapsed / 1000000000u;
	ts->tv_nsec = elapsed % 1000000000u;
	if (!stalled) {
		unsigned row = elapsed / 64000 % 625;
		regs[TCON_DEBUG] = row < 313 ? row : FIELD_POL | (row - 313);
		regs[TCON_DEBUG] |= elapsed % 64000 ? 0xefffe000u : 0;
	}
	elapsed += 32000;
	return 0;
}

int main(void)
{
	const char *required[] = {
		"proc/device-tree/compatible", TCON_NODE "/compatible", TCON_NODE "/reg",
		TCON_NODE "/srgn,dual-display", "sys/class/graphics/fb0/name",
		"sys/class/graphics/fb1/name", NULL
	};
	assert(IsDualEpass());
	for (unsigned i = 0; required[i]; i++) {
		assert(!rename(required[i], "saved"));
		assert(!IsDualEpass());
		assert(!rename("saved", required[i]));
	}
	assert(!rename("wrong", "sys/class/graphics/fb1/name"));
	assert(!IsDualEpass());

	struct Timing s = {0};
	Sample(&s, 35, 1000);
	Sample(&s, FIELD_POL | 235, 2000); /* missed endpoint */
	Sample(&s, FIELD_POL | 35, 3000);
	Sample(&s, FIELD_POL | 0, 4000);   /* missed field edge */
	Sample(&s, FIELD_POL | 235, 5000);
	assert(!s.lines && !s.fields);
	uint32_t odd[] = { 64000, 64100, 63900, 64000, 900000 };
	assert(Median(odd, 5) == 64000);

	assert(Measure(regs) && !elapsed);
	regs[TCON1_CTL] = (1u << 31) | (1u << 20);
	assert(!Measure(regs) && elapsed < 1100000000u);
	stalled = true;
	elapsed = 0;
	assert(Measure(regs) && elapsed == 2000000000u + 32000);
	return 0;
}
C
"${HOSTCC:-cc}" -std=c11 -Wall -Wextra -Werror -O2 "$work/test.c" -o "$work/test"
cd "$work"
tcon=proc/device-tree/soc/lcd-controller@1c0c000
mkdir -p "$tcon" sys/class/graphics/fb0 sys/class/graphics/fb1
printf 'rhodesisland,electric-pass\000allwinner,suniv-f1c200s\000' > proc/device-tree/compatible
printf 'allwinner,suniv-f1c100s-tcon\000allwinner,sun4i-a10-tcon\000' > "$tcon/compatible"
printf '\001\300\300\000\000\000\020\000' > "$tcon/reg"
touch "$tcon/srgn,dual-display"
printf 'suniv-ddma\n' > sys/class/graphics/fb0/name
printf 'epass-tv\n' > sys/class/graphics/fb1/name
printf 'epass-tv-extra\n' > wrong
./test >out 2>err || { cat out err; exit 1; }
grep -q 'highest_line 312$' out
grep -Fx 'median_field_us 20000 (50 samples) median_line_ns 64000 (50 samples)' out
grep -q 'Insufficient samples: 0 fields, 0 lines' err
echo 'ePass dual-display guards, field and line timing, and timeout passed'
