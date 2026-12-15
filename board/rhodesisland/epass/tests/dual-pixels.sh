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
typedef u32 __le32;
#define IS_ALIGNED(x, a) (((x) & ((a)-1)) == 0)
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
static unsigned int word_reads;
static u32 ReadWord(const __le32 *p)
{
	assert(IS_ALIGNED((uintptr_t)p, 4));
	word_reads++;
	return Read32((const u8 *)p);
}
#define le32_to_cpup ReadWord
C
sed -n '/^struct LaowuPlane {/,/^};/p; /^static inline u16 LaowuRgb565(/,/^void LaowuCompose(/{ /^void LaowuCompose(/!p; }' \
	"$src/suniv_compose.c" >> "$work/check.c"
cat >> "$work/check.c" <<'C'
/* Compare against the original per-pixel ARGB palette math. Include
 * untouched pixels on both sides, a fractional source origin and odd pitch.
 */
static void CheckC8(void)
{
	static u8 indices[640 * 360] __attribute__((aligned(4)));
	struct Format fmt = { DRM_FORMAT_C8 };
	struct drm_framebuffer fb = { &fmt, {360}, 0 };
	struct drm_plane_state s = { .fb=&fb, .alpha=65535 };
	struct LaowuPlane p = { .s=&s, .data={indices}, .step_x=65536,
			       .step_y=65536, .right=360 };
	const u32 zero[] = { 0x00abcdef, 0x8000ff00, 0xff000000 };
	const u32 steps[] = { 65536, 32768, 93517 };
	u32 raw[256], packed[256];
	u16 row[360], expected[360];

	p.bottom = 640;
	assert(!LaowuVisible(&p, 0) && !LaowuVisible(&p, 255));
	assert(LaowuVisible(&p, 256) && LaowuVisible(&p, 65535));
	p.left = 360;
	assert(!LaowuVisible(&p, 65535));
	p.left = 0;
	p.top = 640;
	assert(!LaowuVisible(&p, 65535));
	p.top = 0;

	memset(row, 0xab, sizeof(row));
	for (int i=0; i<256; i++)
		raw[i] = (u32)i * 0x01000000 | ((i * 0x7135u) & 0xffffff);
	for (int z=0; z<3; z++) {
		raw[0] = zero[z];
		memcpy(packed, raw, sizeof(raw));
		LaowuPackC8(packed);
		assert((packed[0] == 0) == (z == 0));
		if (!z) {
			for (int y=0; y<640; y++)
				LaowuRow(&p,y,row,packed);
			assert(word_reads == 640*90);
			for (int x=0; x<360; x++)
				assert(row[x]==0xabab);
			for (int i=0; i<4096; i++)
				indices[i] = (i & 16) ? 0 : (u8)(i * 73 + i / 16);
		}
		fb.pitches[0] = 601;
		s.crtc_y = -1;
		s.src_y = 0xc000;
		p.step_y = 49152;
		for (int t=0; t<3; t++)
		for (int a=0; a<4; a++)
		for (int k=0; k<32; k++) {
			p.step_x = steps[t];
			p.left = k & 1 ? 3 : 0;
			p.right = p.left + (k < 12 ? k+1 : 357-(k&3));
			s.crtc_x = p.left - (k & 3);
			s.src_x = 0x18000;
			s.alpha = (u32[]){65535, 0, 0x01ff, 0x87fe}[a];
			int y = k & 3;
			u32 sy = (s.src_y + (y - s.crtc_y) * p.step_y) >> 16;
			for (int x=0; x<360; x++)
				expected[x] = row[x] = (u16)(x * 337 + k);
			for (int x=p.left; x<p.right; x++) {
				u32 sx = (s.src_x + (x - s.crtc_x) * p.step_x) >> 16;
				u32 c = raw[indices[sy * fb.pitches[0] + sx]];
				u32 alpha = ((c >> 24) * ((s.alpha >> 8) + 1)) >> 8;
				u16 rgb = ((c >> 8) & 0xf800) | ((c >> 5) & 0x7e0) | ((c >> 3) & 31);
				expected[x] = LaowuMix(expected[x],rgb,alpha);
			}
			LaowuRow(&p,y,row,packed);
			assert(!memcmp(row,expected,sizeof(row)));
		}
	}
}

int main(void)
{
	struct Format fmt = { DRM_FORMAT_NV12 };
	struct drm_framebuffer fb = { &fmt, {64,64}, 1 };
	struct drm_plane_state s = { .fb=&fb, .alpha=65535, .crtc_x=-32 };
	u8 y[4096]={0}, uv[2048]={0};
	u16 row[4]={0};
	u32 pal[256]={0};
	struct LaowuPlane p = { &s, {y,uv}, {0}, 65536,65536,0,3,0,64 };

	CheckC8();
	assert(LaowuOffset(31,31,64,1)==1023);
	assert(LaowuOffset(32,32,64,1)==3072);
	assert(LaowuOffset(32,32,64,0)==2080);
	y[3072]=235; y[3073]=16; y[3074]=81;
	uv[1536]=128; uv[1537]=128; uv[1538]=90; uv[1539]=240;
	LaowuRow(&p,32,row,pal);
	assert(row[0]==0xffff && row[1]==0 && row[2]==0xf800);
	fmt.format=DRM_FORMAT_C8; fb.modifier=0;
	pal[1]=0xff00ff00; pal[2]=0x800000ff;
	LaowuPackC8(pal);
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
cc -Wall -Werror -O2 -fsanitize=undefined,bounds -fno-sanitize-recover=all \
	-I"$src" "$work/check.c" -o "$work/check"
"$work/check"
echo "Laowu scanline and C8 differential tests passed"
if [ -x output/host/bin/arm-linux-gcc ] && command -v qemu-arm >/dev/null; then
	output/host/bin/arm-linux-gcc -Wall -Werror -Os -static -I"$src" \
		"$work/check.c" -o "$work/check-arm"
	qemu-arm "$work/check-arm"
	echo "ARM scanline and C8 differential tests passed"
fi

cat > "$work/icon.c" <<'C'
#include <assert.h>
#include <stdint.h>
#include <stdbool.h>
#include <string.h>
typedef int8_t s8;
typedef uint8_t u8;
typedef uint16_t u16;
typedef uint32_t u32;
#define LAOWU_DUAL
#define BIT(i) (1u << (i))
#define ARRAY_SIZE(a) (sizeof(a)/sizeof(a[0]))
#define DEFINE_MUTEX(name) int name
#define mutex_lock(p) assert(++*(p)==1)
#define mutex_unlock(p) assert(--*(p)==0)
#define wmb() ((void)0)
#include "suniv_pixels.h"
struct fb_info {
	u8 *screen_buffer;
	struct { int xres; } var;
	struct { int line_length; } fix;
};
C
sed -n '/^#define BAT_HWC_W[[:space:]]/,/^\/\* program the HWC registers/p' \
	"$src/sun4i_backend.c" >> "$work/icon.c"
cat >> "$work/icon.c" <<'C'
int main(void)
{
	static u16 pixels[640][360];
	struct fb_info lcd = {(u8 *)pixels, {360}, {720}};
	u16 row[360];
	memset(row, 0x11, sizeof(row));
	for (int y=0; y<640; y++)
		LaowuWriteRow(&lcd,y,row);
	bat_hwc.enabled=true;
	bat_hwc.color=0xffff0000;
	bat_hwc.percent=100;
	LaowuBatteryRefresh();
	assert(pixels[12][292]==0xf800 && pixels[11][292]==0x1111);
	assert(pixels[15][295]==0xf800);
	bat_hwc.percent=0;
	LaowuBatteryRefresh();
	assert(pixels[15][295]==0x1111);
	memset(row,0x22,sizeof(row));
	LaowuWriteRow(&lcd,12,row);
	assert(pixels[12][292]==0xf800);
	bat_hwc.enabled=false;
	LaowuBatteryRefresh();
	for (int y=0; y<640; y++)
		for (int x=0; x<360; x++)
			assert(pixels[y][x] == (y==12 ? 0x2222 : 0x1111));
	return 0;
}
C
cc -Wall -Werror -O2 -fsanitize=undefined,bounds -I"$src" "$work/icon.c" -o "$work/icon"
"$work/icon"
echo "Laowu battery overlay and background restoration passed"
