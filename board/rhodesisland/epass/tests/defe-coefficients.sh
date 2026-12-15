#!/bin/sh
# Model CPU access/return of the four suniv FIR windows.
set -eu
src=${1:-output/build/linux-5.4.99}/drivers/gpu/drm/sun4i
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
cat > "$work/test.c" <<'C'
#include <assert.h>
#include <errno.h>
#include <stdint.h>
typedef uint32_t u32;
#define BIT(n) (1U << (n))
#include "sun4i_frontend_coef.h"
struct regmap { u32 cpu, status, written, fault; };
struct sun4i_frontend { struct regmap *regs; };
static void SetOwner(struct regmap *r, u32 reg, u32 mask, u32 value)
{
	assert(reg == 4 && mask == BIT(23));
	r->cpu = value;
	if (r->fault != (value ? 1 : 2))
		r->status = value ? BIT(11) : 0;
}
static void SetWord(struct regmap *r, u32 reg, u32 value)
{
	assert(r->cpu == BIT(23) && r->status == BIT(11));
	assert((reg & 0xff) < 0x80 && !(reg & 3));
	assert(reg >= 0x400 && reg < 0x780);
	u32 bank = (reg >> 8) - 4, phase = (reg & 127) >> 2;
	assert(bank == r->written % 4 && phase == r->written / 4);
	assert(value == sun4i_frontend_scaler_coef[(bank < 2 ? 9 : 1)*32 + phase]);
	int sum = 0;
	for (int i=0; i<4; i++) sum += (int8_t)(value >> (i*8));
	assert(sum == 64);
	r->written++;
}
#define regmap_write_bits SetOwner
#define regmap_write SetWord
#define regmap_read_poll_timeout(r,a,v,cond,d,t) \
	((v)=(r)->status, (cond) ? 0 : -ETIMEDOUT)
C
sed -n '/^#define SUN4I_FRONTEND_.*\(COEF\|FRM_CTRL_REG\|STATUS_REG\)/p' \
	"$src/sun4i_frontend.h" >> "$work/test.c"
sed -n '/^static u32 sun4i_frontend_coef_ofst(/,/^}/p; /^static int SunivWritebackFilters(/,/^}/p' \
	"$src/sun4i_frontend.c" >> "$work/test.c"
cat >> "$work/test.c" <<'C'
int main(void)
{
	for (int i=0; i<3; i++) {
		struct regmap regs = {.fault=i};
		struct sun4i_frontend fe = {&regs};
		assert(SunivWritebackFilters(&fe,16,16,8,8)==(i ? -ETIMEDOUT : 0));
		assert(regs.written==(i==1 ? 0 : 128) && !regs.cpu);
	}
	return 0;
}
C
cc -Wall -Werror -O2 -I"$src" "$work/test.c" -o "$work/test"
"$work/test"
echo 'DEFE four-tap banks, gain, access and release timeouts passed'
