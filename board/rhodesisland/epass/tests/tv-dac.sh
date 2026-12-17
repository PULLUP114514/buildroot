#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-only
set -eu
src=${1:-output/build/linux-5.4.99}/drivers/gpu/drm/sun4i/sun4i_tv.c
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
cat > "$work/dac.c" <<'C'
#include <assert.h>
#include <stdint.h>
#include <stdbool.h>
#include <string.h>
typedef uint32_t u32;
typedef uint16_t u16;
#define BIT(n) (1u << (n))
#define GENMASK(h,l) ((~0u << (l)) & (~0u >> (31 - (h))))
#define ARRAY_SIZE(a) (sizeof(a)/sizeof((a)[0]))
#define DRM_DEBUG_DRIVER(...) ((void)0)
struct drm_display_mode { const char *name; unsigned vdisplay; };
struct drm_encoder { int unused; };
struct regmap { u32 value[256]; };
#define regmap_write(r,a,x) ((r)->value[(a)/4] = (x))
#define regmap_update_bits(r,a,m,v) regmap_write(r,a,((r)->value[(a)/4]&~(m))|((v)&(m)))
C
sed -n '/^#define SUN4I_TVE_EN_REG/,/^struct sun4i_tv {/{ /^struct sun4i_tv {/!p; }
  /^static const struct video_levels ntsc_video_levels/,/^static const struct tv_mode tv_modes/ p
  /^static const struct tv_mode tv_modes/,/^};/ { /^static const struct tv_mode tv_modes/!p; }
  /^static const struct tv_mode \*sun4i_tv_find_tv_by_mode(/,/^}/p
  /^static const struct sun4i_tv_quirks /,/^};/p' "$src" >> "$work/dac.c"
cat >> "$work/dac.c" <<'C'
struct sun4i_tv {
    struct drm_encoder encoder;
    struct regmap *regs;
    const struct sun4i_tv_quirks *quirks;
};
#define drm_encoder_to_sun4i_tv(e) ((struct sun4i_tv *)(e))
C
sed -n '/^static void sun4i_tv_mode_set(/,/^}/p' "$src" >> "$work/dac.c"
cat >> "$work/dac.c" <<'C'
int main(void)
{
    struct drm_display_mode mode = { .name = "PAL" };
    struct regmap base = {0}, dual = {0}, a10 = {0};
    struct sun4i_tv tv = { .regs = &base, .quirks = &suniv_f1c100s_tv_quirks };
    sun4i_tv_mode_set(&tv.encoder, &mode, &mode);
    tv.regs = &dual;
C
sed -n '/^int LaowuPalInit(/,/^}/ { /tv->quirks = /s/tv->/tv./p; }' "$src" >> "$work/dac.c"
cat >> "$work/dac.c" <<'C'
    assert(tv.quirks == &epass_pal_tv_quirks);
    sun4i_tv_mode_set(&tv.encoder, &mode, &mode);
    assert(dual.value[0x008/4] == 0x433810a1);
    assert(base.value[0x008/4] == 0x03380001);
    assert(dual.value[0x004/4] == 0x07010001);
    assert(!dual.value[0] && !dual.value[0x024/4]);
    dual.value[0x008/4] = base.value[0x008/4];
    assert(!memcmp(&dual, &base, sizeof(base)));
    tv.regs = &a10;
    tv.quirks = &sun4i_a10_tv_quirks;
    sun4i_tv_mode_set(&tv.encoder, &mode, &mode);
    assert(a10.value[0] == 0x43210 && a10.value[0x024/4] == 0x18181818);
    return 0;
}
C
cc -std=c11 -O2 -Wall -Werror -fsanitize=undefined -fno-sanitize-recover=all "$work/dac.c" -o "$work/dac"
"$work/dac"
echo "ePass PAL DAC0, standard suniv and A10 DAC routing passed"
