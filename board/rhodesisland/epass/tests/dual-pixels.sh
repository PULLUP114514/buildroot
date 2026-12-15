#!/bin/sh
# Compile the exact scanline routine with small stand-ins for DRM structs.
set -eu
src=${1:-output/build/linux-5.4.99}/drivers/gpu/drm/sun4i
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
cat > "$work/check.c" <<'C'
#include <assert.h>
#include <stdint.h>
#include <stdbool.h>
#include <string.h>
typedef uint8_t u8;
typedef uint16_t u16;
typedef uint32_t u32;
#include "suniv_pixels.h"
enum { DRM_FORMAT_RGB565, DRM_FORMAT_ARGB1555, DRM_FORMAT_NV12,
       DRM_FORMAT_C8, DRM_FORMAT_RGB888, DRM_FORMAT_ARGB8888 };
#define DRM_FORMAT_MOD_ALLWINNER_TILED 1
struct Format { u32 format; };
struct drm_framebuffer { struct Format *format; u32 pitches[2], modifier; };
struct drm_plane_state {
	struct drm_framebuffer *fb;
	int crtc_x, crtc_y;
	u32 src_x, src_y, alpha;
};
struct dma_buf;
static u16 Read16(const u8 *p) { return p[0] | p[1] << 8; }
static u32 Read32(const u8 *p) { return Read16(p) | (u32)Read16(p+2) << 16; }
#define get_unaligned_le16 Read16
#define get_unaligned_le32 Read32
C
sed -n '/^struct LaowuPlane {/,/^};/p; /^static void LaowuRow(/,/^}/p' \
	"$src/suniv_compose.c" >> "$work/check.c"
cat >> "$work/check.c" <<'C'
int main(void)
{
	struct Format fmt = { DRM_FORMAT_NV12 };
	struct drm_framebuffer fb = { &fmt, {64,64}, 1 };
	struct drm_plane_state s = { .fb=&fb, .alpha=65535, .crtc_x=-32 };
	u8 y[4096]={0}, uv[2048]={0};
	u16 row[4]={0};
	u32 pal[256]={0};
	struct LaowuPlane p = { &s, {y,uv}, {0}, 65536,65536,0,3,0,64 };

	assert(LaowuOffset(31,31,64,1)==1023);
	assert(LaowuOffset(32,32,64,1)==3072);
	assert(LaowuOffset(32,32,64,0)==2080);
	y[3072]=235; y[3073]=16; y[3074]=81;
	uv[1536]=128; uv[1537]=128; uv[1538]=90; uv[1539]=240;
	LaowuRow(&p,32,row,pal);
	assert(row[0]==0xffff && row[1]==0 && row[2]==0xf800);
	fmt.format=DRM_FORMAT_C8; fb.modifier=0;
	pal[1]=0xff00ff00; pal[2]=0x800000ff;
	y[32]=0; y[33]=1; y[34]=2;
	LaowuRow(&p,0,row,pal);
	assert(row[0]==0xffff && row[1]==0x07e0 && row[2]==0x780f);
	fmt.format=DRM_FORMAT_RGB565; s.crtc_x=0;
	y[0]=31; y[1]=0; y[2]=0; y[3]=248;
	LaowuRow(&p,0,row,pal);
	assert(row[0]==31 && row[1]==0xf800);
	fmt.format=DRM_FORMAT_ARGB8888; p.step_x=32768;
	y[0]=0; y[1]=255; y[2]=0; y[3]=255;
	LaowuRow(&p,0,row,pal);
	assert(row[0]==0x07e0 && row[1]==0x07e0 && !row[3]);
	return 0;
}
C
cc -Wall -Werror -O2 -fsanitize=undefined,bounds -I"$src" "$work/check.c" -o "$work/check"
"$work/check"
echo "Laowu scanline tests passed"
