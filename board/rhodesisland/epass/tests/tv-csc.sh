#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-only
set -eu
src=${1:-output/build/linux-5.4.99}/drivers/gpu/drm/sun4i
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
cat >"$work/csc.c" <<'C'
#include <assert.h>
#include <stdint.h>
#include <stddef.h>
typedef uint16_t u16;
typedef uint32_t u32;
#define BIT(n) (1u << (n))
#define GENMASK(h,l) ((~0u << (l)) & (~0u >> (31 - (h))))
#define ARRAY_SIZE(a) (sizeof(a)/sizeof((a)[0]))
struct regmap { u32 word[0xa00/4], commits; };
struct sunxi_engine { struct regmap *regs; };
struct fb_info { struct { u32 smem_start, line_length; } fix; };
#define regmap_write(r,a,v) ((r)->word[(a)/4]=(v))
#define regmap_update_bits(r,a,m,v) regmap_write(r,a,((r)->word[(a)/4]&~(m))|((v)&(m)))
#define sun4i_backend_commit(e) (++(e)->regs->commits)
C
sed -n '/^#define SUN4I_BACKEND_MODCTL_REG/,/^#define SUN4I_BACKEND_OCBCONS_REG/p' "$src/sun4i_backend.h" >>"$work/csc.c"
sed -n '/^static void SunivPalCsc(/,/^}/p; /^void LaowuPalLayer(/,/^}/p' "$src/sun4i_backend.c" >>"$work/csc.c"
cat >>"$work/csc.c" <<'C'
static int Decode(u32 v)
{
	int x=(v >> 16) & 8191;
	return x >= 4096 ? x-8192 : x;
}
static void Check(const u32 *c, int r, int g, int b, int y, int u, int v)
{
	const int ref[]={y,u,v};
	for (int i=0;i<3;i++,c+=4) {
		int x=(Decode(c[0])*g + Decode(c[1])*r + Decode(c[2])*b +
		       Decode(c[3])*64 + 512)/1024;
		assert(x >= ref[i]-1 && x <= ref[i]+1);
	}
}
int main(void)
{
	struct regmap regs={0};
	struct sunxi_engine engine={&regs};
	struct fb_info tv={{0x1cd0000,1440}};
	u32 *c=regs.word+0x950/4;
	for(int i=0;i<12;i++) c[i]=0x1357+i;
	LaowuPalLayer(&engine,&tv);
	assert(regs.commits==1 && (regs.word[0x800/4]&BIT(5)));
	assert(regs.word[0x808/4]==0x023f02cf && regs.word[0x840/4]==11520);
	assert(regs.word[0x850/4]==tv.fix.smem_start*8);
	for(int i=0;i<12;i++) assert((c[i]&0xffff)==0x1357u+i);
	for(int i=0x9c0/4;i<0xa00/4;i++) assert(!regs.word[i]);
	Check(c,0,0,0,16,128,128);
	Check(c,255,255,255,235,128,128);
	Check(c,255,0,0,81,90,240);
	Check(c,0,255,0,145,54,34);
	Check(c,0,0,255,41,240,110);
	LaowuPalLayer(&engine,NULL);
	assert(regs.commits==2 && !regs.word[0x800/4]);
	return 0;
}
C
cc -Wall -Werror -O2 -fsanitize=undefined -fno-sanitize-recover=all "$work/csc.c" -o "$work/csc"
"$work/csc"
echo "suniv PAL DEBE register and BT.601 color tests passed"
