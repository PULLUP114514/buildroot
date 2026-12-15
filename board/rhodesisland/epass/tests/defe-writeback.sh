#!/bin/sh
# Exercise actual job selection, self-test, start/stop and fallback code with
# a fake register file. No board or physical MMIO required.
set -eu
src=${1:-output/build/linux-5.4.99}/drivers/gpu/drm/sun4i
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
cat > "$work/fe.c" <<'C'
#include <assert.h>
#include <errno.h>
#include <stdbool.h>
#include <stdint.h>
#include <string.h>
typedef uint8_t u8;
typedef uint16_t u16;
typedef uint32_t u32;
typedef uint32_t dma_addr_t;
typedef int ktime_t;
struct mutex { int unused; };
struct regmap { u32 dest, ctrl, status, irq; };
struct sun4i_frontend { struct regmap *regs; };
#define PAGE_ALIGN(n) (((n)+4095)&~4095)
#define BIT(n) (1U<<(n))
#define SUN4I_FRONTEND_FRM_CTRL_REG 4
#define SUN4I_FRONTEND_FRM_CTRL_REG_RDY BIT(0)
#define SUN4I_FRONTEND_FRM_CTRL_COEF_RDY BIT(1)
#define SUN4I_FRONTEND_FRM_CTRL_FRM_START BIT(16)
#define SUN4I_FRONTEND_STATUS_REG 0x68
#define READ_ONCE(x) (x)
#define WRITE_ONCE(x,v) ((x)=(v))
#define dma_wmb() ((void)0)
#define dma_rmb() ((void)0)
#define dev_warn(...) ((void)0)
#include "suniv_scaler.h"
C
sed -n '/^#define FE_WB_ADDR/,/^};/p' "$src/suniv_scaler.c" >> "$work/fe.c"
cat >> "$work/fe.c" <<'C'
enum { GOOD, EMPTY, BUSY, BAD_COLOUR, OVERRUN, SETUP_FAILED, SHORT_FRAME };
static int fault;
static u32 words[FE_BYTES/4];
static struct LaowuJob job;
static void Write(struct regmap *r, u32 addr, u32 value)
{
	if (addr == FE_WB_ADDR) {
		r->dest = value;
		return;
	}
	if (addr == FE_INT_STATUS) {
		r->irq &= ~value;
		return;
	}
	assert(addr == SUN4I_FRONTEND_FRM_CTRL_REG && (value & BIT(11)));
	r->ctrl = value;
	if (!(value & BIT(16))) {
		r->status = 0;
		return;
	}
	assert(value == (BIT(16) | BIT(11) | 5) && r->dest == 0x200000 && !r->irq);
	if (fault == EMPTY)
		return;
	if (fault == BUSY)
		r->status = FE_WB_BUSY;
	else
		r->irq = FE_WB_IRQ;
	const u8 *y = (u8 *)words + (job.y - r->dest);
	const u8 *uv = (u8 *)words + (job.uv - r->dest);
	assert(job.tiled && job.width == 64 && job.height == 64);
	assert(job.out_w == 32 && job.out_h == 32);
	for (int row = 0; row < 32; row++)
		for (int col = 0; col < 32; col++) {
			int l = LaowuOffset(2*col, 2*row, 64, true);
			int c = LaowuOffset(2*col, row, 64, true);
			u16 rgb = LaowuYuv(y[l], uv[c], uv[c+1]);
			words[row*32+col] = 0xff000000 | ((rgb & 0xf800) << 8) |
					    ((rgb & 0x7e0) << 5) | ((rgb & 31) << 3);
		}
	if (fault == BAD_COLOUR) words[8*32+8] = 0xff0000ff;
	if (fault == OVERRUN) words[32*32] = 0;
	if (fault == SHORT_FRAME) words[32*32-1] = 0;
}
#define regmap_write Write
#define regmap_read(r,a,v) (*(v)=(r)->irq)
#define regmap_read_poll_timeout(r,a,v,cond,delay,timeout) \
	((v)=(r)->status, (cond) ? 0 : -ETIMEDOUT)
static int Setup(struct sun4i_frontend *fe, const struct LaowuJob *j)
{
	assert(fe->regs->ctrl == FE_OUT_DRAM_ONLY);
	job = *j;
	return fault == SETUP_FAILED ? -EIO : 0;
}
#define LaowuFeProgram Setup
C
sed -n '/^static bool LaowuFeComplete/,/^static void LaowuFeStop/{ /^static void LaowuFeStop/!p; }' \
	"$src/suniv_scaler.c" >> "$work/fe.c"
cat >> "$work/fe.c" <<'C'
struct drm_framebuffer { u32 pitches[2], modifier; };
struct drm_plane_state {
	struct drm_framebuffer *fb;
	u32 src_x,src_y,src_w,src_h,crtc_w,crtc_h;
};
#define DRM_FORMAT_MOD_ALLWINNER_TILED 1
#define drm_fb_cma_get_gem_addr(fb,s,i) (0x200000+FE_TEST_OFFSET+4096*(i))
#define ktime_get() 1
#define ktime_us_delta(a,b) ((a)-(b))
static void LaowuFeFail(struct LaowuScaler *sc, int err)
{
	sc->error = err;
	sc->ready = false;
}
C
sed -n '/^const u32 \*LaowuFeConvert/,/^}/p' "$src/suniv_scaler.c" >> "$work/fe.c"
cat >> "$work/fe.c" <<'C'
int main(void)
{
	struct regmap regs = {0};
	struct sun4i_frontend fe = { &regs };
	struct LaowuScaler sc = { .fe=&fe, .pixels=words, .dma=0x200000 };
	struct drm_framebuffer fb = { {64,64}, 1 };
	struct drm_plane_state s = { &fb, 0,0,64<<16,64<<16,32,32 };
	const int expect[] = {0,-ETIMEDOUT,-ETIMEDOUT,-EILSEQ,-EOVERFLOW,-EIO,-ETIMEDOUT};
	for (fault=0; fault<7; fault++) {
		assert(LaowuFeTest(&sc)==expect[fault]);
		assert(regs.ctrl==FE_OUT_DRAM_ONLY);
	}
	fault=GOOD;
	sc.ready=true;
	assert(LaowuFeConvert(&sc,&s)==words && sc.frames==1);
	s.src_x=65536;
	assert(!LaowuFeConvert(&sc,&s) && sc.skipped==1 && sc.ready);
	s.src_x=0;
	s.crtc_w=364;
	assert(!LaowuFeConvert(&sc,&s) && sc.skipped==2);
	s.crtc_w=32;
	fb.pitches[1]=65;
	assert(!LaowuFeConvert(&sc,&s) && sc.skipped==3);
	fb.pitches[1]=64;
	fault=BUSY;
	assert(!LaowuFeConvert(&sc,&s) && !sc.ready && sc.error==-ETIMEDOUT);
	fault=GOOD;
	assert(!LaowuFeConvert(&sc,&s) && sc.frames==1);
	u16 row[3] = {0,0,0x1234};
	u32 colors[362] = {0xffff0000, 0xff0000ff};
	LaowuVideoRow(row,colors,2,255);
	assert(row[0]==0xf800 && row[1]==31 && row[2]==0x1234);
	LaowuVideoRow(row,colors+1,1,128);
	assert(row[0]==0x780f);
	u16 pixels[362];
	for (int i=0;i<362;i++)
		colors[i]=i*0x103f2a1U;
	for (int n=0;n<=360;n++) {
		memset(pixels,0x5a,sizeof(pixels));
		LaowuVideoRow(pixels+1,colors+1,n,255);
		assert(pixels[0]==0x5a5a && pixels[n+1]==0x5a5a);
		for (int x=1;x<=n;x++) {
			u32 c=colors[x];
			assert(pixels[x]==(((c>>19)&31)<<11 | ((c>>10)&63)<<5 | ((c>>3)&31)));
		}
	}
	return 0;
}
C
cc -Wall -Werror -O2 -fsanitize=undefined,bounds -fno-sanitize-recover=all \
	-I"$src" "$work/fe.c" -o "$work/fe"
"$work/fe"
if [ -x output/host/bin/arm-linux-gcc ] && command -v qemu-arm >/dev/null; then
	output/host/bin/arm-linux-gcc -Wall -Werror -Os -static -I"$src" \
		"$work/fe.c" -o "$work/fe-arm"
	qemu-arm "$work/fe-arm"
	echo "ARM DEFE mock passed"
fi
echo "DEFE self-test, error detection, fallback and blending passed"
