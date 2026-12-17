#!/bin/sh
# Exercise the kernel's LCD sampling and route selection without MMIO.
set -eu
drivers=${1:-output/build/linux-5.4.99}/drivers
drm="$drivers/gpu/drm/sun4i"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
cat > "$work/test.c" <<'C'
#include <assert.h>
#include <errno.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>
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
struct device { bool of_node; };
struct drm_display_mode { int placeholder; };
struct Quirks { bool has_channel_0, has_channel_1; };
struct Clock { int users, locks, rate; };
struct sun4i_tcon {
	struct device *dev;
	struct Quirks *quirks;
	struct Clock *clk, *tv_parent, *sclk0, *sclk1, *dclk;
	struct fb_info *lcd, *tv;
	bool lcd_only;
	u32 lcd_div;
};
static struct Clock bus, ch0, ch1 = {.rate=13500000}, parent, dot;
static struct fb_info lcd, tv;
static bool LcdOnly, LcdFallback, LaowuWriteback, attached, encoder_ready;
static int result, dot_error, stopped, debe, pal, fe, capture;
static u32 irq;
static u32 panel_div, hardware_div;

static struct Clock *GetClock(struct device *dev, const char *name)
{
	if (!strcmp(name,"ahb")) return &bus;
	if (!strcmp(name,"tcon-ch0")) return &ch0;
	assert(!LcdOnly);
	if (!strcmp(name,"tcon-ch1")) return &ch1;
	assert(!strcmp(name,"tv-2x"));
	return &parent;
}
static int EnableClock(struct Clock *c)
{
	if (c==&dot && dot_error) return dot_error;
	assert(c && ++c->users==1);
	return 0;
}
static int LockClock(struct Clock *c, int rate)
{
	assert(c && ++c->locks==1);
	assert((c==&ch0 && rate==216000000) || (c==&parent && rate==27000000));
	c->rate=rate;
	return 0;
}

#undef readl
#undef dev_info
#define readl(p) hardware_div
#define BIT(n) (1U<<(n))
#define GENMASK(h,l) ((~0U<<(l)) & (~0U>>(31-(h))))
#define DRM_DEBUG_DRIVER(...) ((void)0)
#define dev_info(d,...) ((void)(d))
#define dev_err(...) ((void)0)
#define dev_warn(...) ((void)0)
#define of_property_read_bool(node,key) ((node) && !strcmp(key,"srgn,dual-display"))
#define of_find_property(node,key,p) ((node) && !strcmp(key,"srgn,ddma-clock-div") && panel_div)
#define of_property_read_u32(node,key,p) (*(p)=panel_div,0)
#define engine_to_sun4i_backend(e) (&(e)->be)
#define devm_clk_get GetClock
#define IS_ERR(p) (!(p))
#define PTR_ERR(p) (-EIO)
#define clk_get_rate(c) ((c)->rate)
#define clk_set_rate_exclusive LockClock
#define clk_rate_exclusive_put(c) assert((c) && --(c)->locks==0)
#define clk_prepare_enable EnableClock
#define clk_disable_unprepare(c) assert((c) && --(c)->users==0)
#define to_platform_device(d) (d)
#define LaowuStart(d,b,div,out) (assert((div)==hardware_div && ch0.locks), result ? result : (*(out)=&lcd,0))
#define LaowuStop(l) (assert(!attached && (l)==&lcd), ++stopped)
#define LaowuBatteryDetach() (attached=false)
#define LaowuFeInit(t) (assert((t)->lcd && ++fe==1))
#define LaowuFeExit(t) (assert((t)->lcd && --fe==0))
#define LaowuCaptureInit(t) assert(!LcdOnly && ++capture==1)
#define LaowuCaptureExit(t) assert(!LcdOnly && --capture==0)
#define LaowuPalInit(t,m) (assert(!LcdOnly && !encoder_ready), (void)(m), encoder_ready=true, 0)
#define sun4i_tcon1_mode_set(t,m) assert(!LcdOnly)
#define LaowuPalEnable(t,on) do { assert(encoder_ready); pal=encoder_ready=(on); } while (0)
#define LaowuTvBuffer(d) (assert(!LcdOnly), &tv)
#define LaowuPalLayer(e,f) assert(!LcdOnly)
#define unregister_framebuffer(f) assert(!LcdOnly && (f)==&tv)
#define regmap_write(r,a,v) (assert((a)==0x800 && (v)==3), ++debe, 0)
#define regmap_update_bits(r,a,m,v) do { \
	if ((a)==4) irq=(v)&(m); else assert(!LcdOnly && (a)==0x90); \
} while (0)
C
sed -n '/^#define SUN4I_BACKEND_MODCTL_/p' "$drm/sun4i_backend.h" >> "$work/test.c"
sed -n '/^int Sun4iBackendStart(/,/^}/p' "$drm/sun4i_backend.c" >> "$work/test.c"
sed -n '/^#define SUN4I_TCON_GINT0_/p; /^#define SUN4I_TCON1_CTL_/p' \
	"$drm/sun4i_tcon.h" >> "$work/test.c"
sed -n '/^void sun4i_tcon_enable_vblank(/,/^}/p
	/^static int sun4i_tcon_init_clocks(/,/^}/p
	/^static void sun4i_tcon_free_clocks(/,/^}/p
	/^bool LaowuUseLcdOnly(/,/^}/p
	/^static int StartDualLcd(/,/^}/p
	/^static void StopDualLcd(/,/^}/p
	/^static int StartDrmOutputs(/,/^}/p
	/^static void LaowuDualStop(/,/^}/p' "$drm/sun4i_tcon.c" >> "$work/test.c"
cat >> "$work/test.c" <<'C'
static void CheckRoute(bool only, bool writeback, u32 divider)
{
	struct sunxi_engine engine = {{true}};
	struct device dev = {0};
	struct Quirks quirks = {true,true};
	struct sun4i_tcon tcon = {.dev=&dev,.dclk=&dot,.quirks=&quirks};
	LcdOnly=only;
	LaowuWriteback=writeback;
	assert(!LaowuUseLcdOnly(&dev)); /* normal DT */
	dev.of_node=true;
	tcon.lcd_only=LaowuUseLcdOnly(&dev);
	assert(tcon.lcd_only==only);
	assert(!sun4i_tcon_init_clocks(&dev,&tcon));
	assert(bus.users && ch0.users && !!tcon.sclk1==!only);
	stopped=debe=0;
	hardware_div=only || divider==14 ? 14 : 9;
	if (!only) {
		panel_div=1;
		assert(StartDualLcd(&tcon,&engine)==-EINVAL);
		assert(!ch0.locks && !parent.locks);
	}
	panel_div=divider;
	result=-ENOMEM;
	assert(StartDualLcd(&tcon,&engine)==-ENOMEM && !LcdFallback && !debe);
	assert(!ch0.locks && !parent.locks);
	result=0;
	dot_error=-ENOLINK; /* Only an LCD probe failure should select DEBE. */
	assert(StartDualLcd(&tcon,&engine)==-ENOLINK && !LcdFallback && !debe);
	assert(!tcon.lcd && stopped==1 && !ch0.locks && !parent.locks);
	dot_error=0;
	result=-ENOLINK;
	assert(!StartDualLcd(&tcon,&engine) && !engine.be.dual && LcdFallback);
	assert(!ch0.locks && !parent.locks && !dot.users && !tcon.lcd);
	assert(debe==only && !fe && !capture && !pal);
	sun4i_tcon_enable_vblank(&tcon,true);
	assert(irq==(only ? BIT(31) : (BIT(31)|BIT(30)|BIT(27))));
	engine.be.dual=true;
	debe=0;
	result=0;
	assert(!StartDualLcd(&tcon,&engine) && engine.be.dual && !LcdFallback);
	assert(ch0.locks && parent.locks==!only && dot.users && tcon.lcd);
	if (!only) {
		hardware_div++;
		assert(StartDrmOutputs(&tcon,&engine)==-ERANGE && !pal && !encoder_ready);
		hardware_div--;
	}
	assert(!StartDrmOutputs(&tcon,&engine));
	assert(fe==(only || writeback) && capture==(!only && writeback));
	assert(!!tcon.tv==!only && pal==!only && ch1.users==!only && !debe);
	sun4i_tcon_enable_vblank(&tcon,true);
	assert(irq==BIT(31));
	sun4i_tcon_enable_vblank(&tcon,false);
	assert(!irq);
	attached=true;
	LaowuDualStop(&tcon);
	sun4i_tcon_free_clocks(&tcon);
	assert(!bus.users && !ch0.users && !ch1.users && !dot.users);
	assert(!ch0.locks && !parent.locks && !tcon.lcd && stopped==2);
	assert(!attached && !fe && !capture && !pal && !debe);
}

int main(void)
{
	struct LaowuLcd mock = {0};
	struct fb_info fb = {&mock};
	for (mode=NORMAL; mode<=LATE; mode++) {
		samples=0;
		assert(CheckScanout(&fb) == (mode==NORMAL || mode==LATE));
		assert(samples==(mode==NORMAL ? 33 : 66));
	}
	CheckRoute(false,false,0);
	CheckRoute(false,true,0);
	CheckRoute(false,false,14);
	CheckRoute(false,true,14);
	CheckRoute(true,false,0);
	CheckRoute(true,true,14);
	return 0;
}
C
cc -Wall -Werror -O2 -fsanitize=undefined "$work/test.c" -o "$work/test"
"$work/test"
echo 'LCD sampling, DEBE fallback, DEFE-only and dual routing, VBlank and clock cleanup passed'
