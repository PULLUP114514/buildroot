#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-only
# Test the built kernel's one-shot DEBE code against a memory-backed engine.
set -eu
src=${1:-output/build/linux-5.4.99}/drivers/gpu/drm/sun4i/suniv_capture.c
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
cat > "$work/check.c" <<'C'
#include <assert.h>
#include <errno.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>

typedef uint8_t u8;
typedef uint32_t u32;
typedef uint64_t u64;
typedef uint32_t dma_addr_t;
struct mutex { int lock; };
struct device { int id; };
enum Result { FULL, FIELD, UNTOUCHED, BUSY, ERROR, OVERRUN, LOAD_STUCK };
struct regmap {
	u32 load, ctl, size, addr, pitch;
	enum Result result;
	unsigned int triggers;
};

#define BIT(x) (1U << (x))
#define BIT_ULL(x) (1ULL << (x))
#define PAGE_SIZE 4096
#define PAGE_ALIGN(x) (((x) + PAGE_SIZE - 1) & ~(PAGE_SIZE - 1))
#define dma_wmb() ((void)0)
#define dma_rmb() ((void)0)
#define cond_resched() ((void)0)
#define SUN4I_BACKEND_REGBUFFCTL_REG 0x870
#define SUN4I_BACKEND_REGBUFFCTL_LOADCTL BIT(0)
#define SUN4I_BACKEND_REGBUFFCTL_AUTOLOAD_DIS BIT(1)
#define SUN4I_BACKEND_WBCTL_REG 0x8f0
#define SUN4I_BACKEND_DISSIZE_REG 0x808
#define SUN4I_BACKEND_WBADD_REG 0x8f4
#define SUN4I_BACKEND_WBLINEWIDTH_REG 0x8f8
#define SUN4I_BACKEND_DISSIZE(w, h) ((((h) - 1) << 16) | ((w) - 1))
#define regmap_read_poll_timeout(r, addr, val, when, us, timeout) \
	((val) = (addr) == SUN4I_BACKEND_REGBUFFCTL_REG ? (r)->load : (r)->ctl, \
	 (when) ? 0 : -ETIMEDOUT)
#define regmap_read(r, reg, out) \
	(assert((reg) == SUN4I_BACKEND_DISSIZE_REG), *(out) = (r)->size, 0)
#define regmap_write WriteReg
#define memchr_inv FindChange
#define dma_alloc_wc(dev, len, addr, gfp) Allocate((len), (addr))
#define dma_free_wc(dev, len, pixels, addr) Release(pixels)
static u32 bus = 0x10000;
static u8 *buffer;

static const u8 *FindChange(const u8 *p, u8 value, size_t n)
{
	while (n--) {
		if (*p != value)
			return p;
		p++;
	}
	return NULL;
}

static u32 *Allocate(size_t len, dma_addr_t *addr)
{
	assert(!buffer);
	*addr = bus;
	buffer = malloc(len);
	assert(buffer);
	return (u32 *)buffer;
}

static void Release(u32 *pixels)
{
	assert(buffer == (u8 *)pixels);
	free(buffer);
	buffer = NULL;
}

static int WriteReg(struct regmap *r, int reg, u32 value);
C
sed -n '/^#define WB_ENABLE/,/^static ssize_t LaowuCaptureShow/{ /^static ssize_t LaowuCaptureShow/!p; }' \
	"$src" >> "$work/check.c"
cat >> "$work/check.c" <<'C'

static int WriteReg(struct regmap *r, int reg, u32 value)
{
	switch (reg) {
	case SUN4I_BACKEND_WBADD_REG:
		r->addr = value;
		break;
	case SUN4I_BACKEND_WBLINEWIDTH_REG:
		r->pitch = value;
		break;
	case SUN4I_BACKEND_WBCTL_REG:
		assert(value == 1); /* Never bypass PAL with WB_ONLY. */
		r->ctl = value;
		break;
	case SUN4I_BACKEND_REGBUFFCTL_REG:
		assert(value == 3 && r->ctl == 1);
		assert(r->addr == bus * 8 && r->pitch == 720 * 32);
		r->triggers++;
		r->ctl = 0;
		switch (r->result) {
		case FULL:
			memset(buffer, 33, 720 * 576 * 4);
			break;
		case FIELD:
			for (int y = 0; y < 576; y += 2)
				memset(buffer + y * 720 * 4, 33, 720 * 4);
			break;
		case UNTOUCHED:
			break;
		case BUSY:
			r->ctl = BIT(8); /* ENABLE self-cleared but DRAM still busy. */
			break;
		case ERROR:
			r->ctl = BIT(9);
			break;
		case OVERRUN:
			memset(buffer, 33, 720 * 576 * 4 + 1);
			break;
		case LOAD_STUCK:
			r->load = 1;
			break;
		}
		break;
	default:
		assert(0); /* No writes to DEBE layers, output mux or CSC. */
	}
	return 0;
}

int main(void)
{
	struct regmap regs = { .size = SUN4I_BACKEND_DISSIZE(720, 576) };
	struct LaowuCapture cap = { .regs = &regs };

	assert(CAP_BYTES == 1658880 && CAP_ALLOC > CAP_BYTES);
	assert(!LaowuCaptureTake(&cap) && cap.rows == 576);
	assert(!LaowuCaptureRelease(&cap) && !buffer);
	regs.result = FIELD;
	assert(LaowuCaptureTake(&cap) == -ENODATA && cap.rows == 288);
	assert(!LaowuCaptureRelease(&cap) && !buffer);
	regs.result = UNTOUCHED;
	assert(LaowuCaptureTake(&cap) == -ENODATA && cap.rows == 0);
	assert(!LaowuCaptureRelease(&cap) && !buffer);
	regs.result = ERROR;
	assert(LaowuCaptureTake(&cap) == -EIO);
	assert(!LaowuCaptureRelease(&cap) && !buffer);
	regs.ctl = 0;
	regs.result = OVERRUN;
	assert(LaowuCaptureTake(&cap) == -EOVERFLOW);
	assert(!LaowuCaptureRelease(&cap) && !buffer);
	for (int i = 0; i < 2; i++) {
		regs.result = i ? BUSY : LOAD_STUCK;
		assert(LaowuCaptureTake(&cap) == -ETIMEDOUT && cap.armed);
		assert(LaowuCaptureRelease(&cap) == -ETIMEDOUT && buffer);
		regs.ctl = regs.load = 0;
		assert(!LaowuCaptureRelease(&cap) && !buffer);
	}
	bus = 0x20000000;
	assert(LaowuCaptureTake(&cap) == -ERANGE);
	assert(!LaowuCaptureRelease(&cap) && !buffer);
	regs.size = SUN4I_BACKEND_DISSIZE(1280, 720);
	assert(LaowuCaptureTake(&cap) == -EINVAL && !buffer);
	assert(regs.triggers == 7);
	return 0;
}
C
"${HOSTCC:-cc}" -Wall -Werror -O2 -fsanitize=undefined,bounds \
	-fno-sanitize-recover=all "$work/check.c" -o "$work/check"
"$work/check"
echo "DEBE capture full/field, guard, DMA lifetime and address checks passed"
