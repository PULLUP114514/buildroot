#!/bin/sh
# Exercise the kernel's LCD sampling and route selection without MMIO.
set -eu
drivers=${1:-output/build/linux-5.4.99}/drivers
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
cat > "$work/test.c" <<'C'
#include <assert.h>
#include <errno.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
typedef uint32_t u32;
#define min(a,b) ((a)<(b)?(a):(b))
#define max(a,b) ((a)>(b)?(a):(b))
struct fb_info { void *par; };
struct LaowuLcd { u32 base, cookie, chan; };
struct dma_tx_state { u32 residue; };
enum Mode { NORMAL, NO_REQUEST, NO_RELOAD, NO_TIMING, LATE };
static enum Mode mode;
static unsigned int samples;
#define usleep_range(a,b) ((void)0)
#define dev_info(...) ((void)0)
#define TCON_DEBUG 0xfc
static u32 ReadDebug(u32 reg)
{
	assert(reg==TCON_DEBUG);
	return mode == NO_TIMING ? 0 : ((samples*71)%670)<<16;
}
#define readl ReadDebug
static void GetState(u32 chan, u32 cookie, struct dma_tx_state *s)
{
	samples++;
	s->residue = 460800;
	if (mode == NO_REQUEST || (mode == LATE && samples <= 33))
		return;
	s->residue -= mode == NO_RELOAD ? samples*512 : (samples%11)*38000;
}
#define dmaengine_tx_status GetState
C
sed -n '/^struct ScanoutProbe {/,/^static ssize_t ScanoutStatus(/{ /^static ssize_t ScanoutStatus(/!p; }' \
	"$drivers/staging/shirogane/tcon-ddma.c" >> "$work/test.c"
cat >> "$work/test.c" <<'C'
struct sun4i_backend { bool dual; };
struct sunxi_engine { struct sun4i_backend be; };
struct device { int placeholder; };
struct sun4i_tcon { struct device *dev; void *tv_parent, *sclk0, *dclk, *lcd, *base; };
static bool LcdFallback;
static int result, locks, clocks, lcd, stopped;
#define engine_to_sun4i_backend(e) (&(e)->be)
#define devm_clk_get(dev,name) ((void *)(dev))
#define IS_ERR(p) (!(p))
#define PTR_ERR(p) (-EIO)
#define clk_set_rate_exclusive(c,hz) (++locks,0)
#define clk_rate_exclusive_put(c) (--locks)
#define clk_prepare_enable(c) (++clocks,0)
#define clk_disable_unprepare(c) (--clocks)
#define to_platform_device(d) (d)
#define dev_warn(...) ((void)0)
#define LaowuStart(d,b,out) (result ? result : (*(out)=&lcd,0))
#define LaowuStop(l) (++stopped)
C
sed -n '/^static int StartDualLcd(/,/^}/p; /^static void StopDualLcd(/,/^}/p' \
	"$drivers/gpu/drm/sun4i/sun4i_tcon.c" >> "$work/test.c"
cat >> "$work/test.c" <<'C'
int main(void)
{
	struct LaowuLcd mock = {0};
	struct fb_info fb = {&mock};
	struct sunxi_engine engine = {{true}};
	struct device dev = {0};
	struct sun4i_tcon tcon = {.dev=&dev};
	for (mode=NORMAL; mode<=LATE; mode++) {
		samples=0;
		assert(CheckScanout(&fb) == (mode==NORMAL || mode==LATE));
		assert(samples==(mode==NORMAL ? 33 : 66));
	}
	result=-ENOMEM;
	assert(StartDualLcd(&tcon,&engine)==-ENOMEM && !LcdFallback && !locks);
	result=-ENOLINK;
	assert(!StartDualLcd(&tcon,&engine) && !engine.be.dual && LcdFallback);
	assert(!locks && !clocks && !tcon.lcd);
	engine.be.dual=true;
	result=0;
	assert(!StartDualLcd(&tcon,&engine) && engine.be.dual && !LcdFallback);
	assert(locks==2 && clocks==1 && tcon.lcd);
	StopDualLcd(&tcon);
	assert(!locks && !clocks && !tcon.lcd && stopped==1);
	return 0;
}
C
cc -Wall -Werror -O2 "$work/test.c" -o "$work/test"
"$work/test"
echo 'LCD sampling, timeout fallback, DRM routing and clock cleanup passed'
