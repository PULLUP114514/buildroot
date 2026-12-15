#!/bin/sh
# Host-side register test for the suniv LCD word transfer and shared gate.
set -eu
kernel=${1:-output/build/linux-5.4.99}
dma="$kernel/drivers/dma/sun4i-dma.c"
lcd="$kernel/drivers/staging/shirogane/tcon-ddma.c"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
cat > "$work/test.c" <<'C'
#include <assert.h>
#include <errno.h>
#include <stdbool.h>
#include <stdint.h>
typedef uint32_t u32;
#define BIT(n) (1U << (n))
#define __iomem
#define spin_lock_irqsave(l,f) ((f)=0)
#define spin_unlock_irqrestore(l,f) ((void)(f))
#define readl(p) (*(u32 *)(p))
#define writel(x,p) (readl(p)=(x))
struct sun4i_dma_dev { void *base; bool gate_was_on; unsigned int lcd_users; };
struct sun4i_dma_pchan { bool lcd_loop; };
enum {DMA_MEM_TO_DEV=1, DMA_SLAVE_BUSWIDTH_4_BYTES=4};
struct dma_slave_config {
	unsigned int direction, src_addr_width, src_maxburst;
	unsigned int dst_addr_width, dst_maxburst, dst_addr;
};
C
sed -n '/^#define SUN.*DMA.*\(CFG_\|PTY_CFG\|AUTO_GATE\|DRQ_TYPE_\|ADDR_MODE_\)/p; /^static int convert_burst_f1c100s(/,/^}/p; /^static void SunivLcdClock(/,/^}/p' "$dma" >> "$work/test.c"
cat >> "$work/test.c" <<'C'
int main(void)
{
	u32 regs[3] = {0,0,0x190};
	struct sun4i_dma_dev dev = {.base = regs};
	struct sun4i_dma_pchan a = {0}, b = {0};
	const u32 port = 0x01c0c064;
C
sed -n '/struct dma_slave_config cfg = {/,/^	};/p' "$lcd" >> "$work/test.c"
cat >> "$work/test.c" <<'C'
	assert(cfg.src_maxburst == 4 && cfg.dst_maxburst == 1);
	assert(cfg.src_addr_width == 4 && cfg.dst_addr_width == 4);
	u32 cr = SUN4I_DMA_CFG_LOADING | SUN4I_DDMA_CFG_CONT_MODE |
		SUN4I_DDMA_CFG_BYTE_COUNT_MODE_REMAIN |
		SUN4I_DMA_CFG_SRC_BURST_LENGTH(convert_burst_f1c100s(cfg.src_maxburst)) |
		SUN4I_DMA_CFG_DST_BURST_LENGTH(convert_burst_f1c100s(cfg.dst_maxburst)) |
		SUNIV_DMA_CFG_DST_DATA_WIDTH(cfg.dst_addr_width / 2) |
		SUNIV_DMA_CFG_SRC_DATA_WIDTH(cfg.src_addr_width / 2) |
		SUN4I_DMA_CFG_DST_ADDR_MODE(SUN4I_DDMA_ADDR_MODE_IO) |
		SUN4I_DMA_CFG_DST_DRQ_TYPE(SUNIV_DDMA_DRQ_TYPE_LCDC) |
		SUN4I_DMA_CFG_SRC_DRQ_TYPE(SUNIV_DDMA_DRQ_TYPE_SDRAM);
	assert(cr == 0xa2228281);
	SunivLcdClock(&dev, &a, true);
	SunivLcdClock(&dev, &a, true);
	assert(regs[2] == 0x10190 && dev.lcd_users == 1);
	SunivLcdClock(&dev, &b, true);
	SunivLcdClock(&dev, &a, false);
	assert(regs[2] == 0x10190 && dev.lcd_users == 1);
	regs[2] |= 1;
	SunivLcdClock(&dev, &b, false);
	assert(regs[2] == 0x191 && dev.lcd_users == 0);
	regs[2] |= BIT(16);
	SunivLcdClock(&dev, &a, true);
	SunivLcdClock(&dev, &a, false);
	assert(regs[2] == 0x10191 && dev.lcd_users == 0);
	return 0;
}
C
cc -Wall -Werror -O2 "$work/test.c" -o "$work/test"
"$work/test"
echo 'LCDC DDMA 32-bit burst 4/1, CFG and gate lifetime OK'
