#!/bin/sh
# 使用实际的 LaowuVideoRow，分别检查主机 C 路径和 ARM926 汇编路径。
set -eu
src=${1:-output/build/linux-5.4.99}/drivers/gpu/drm/sun4i
arm_cc=${ARM_CC:-output/host/bin/arm-linux-gcc}
if [ ! -r "$src/suniv_pack.h" ]; then
	echo "未找到 $src/suniv_pack.h，请指定已应用 0050 的内核目录。" >&2
	exit 1
fi
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
cat > "$work/check.c" <<'C'
#include <assert.h>
#include <stdbool.h>
#include <stdint.h>
#include <string.h>
#include <sys/mman.h>
#include <unistd.h>
typedef uint8_t u8;
typedef uint16_t u16;
typedef uint32_t u32;
#include "suniv_scaler.h"

static u16 Reference565(u32 x)
{
	return (((x >> 19) & 31) << 11) | (((x >> 10) & 63) << 5) | ((x >> 3) & 31);
}

static void CheckRow(const u32 *src, unsigned int n, unsigned int opacity)
{
	_Alignas(4) u16 row[364];

	/* 目的起点分别为半字和字对齐，模拟裁剪后从奇数列或偶数列开始。 */
	for (unsigned int left = 1; left <= 2; left++) {
		u16 *dst = row + left;

		memset(row, 0x5a, sizeof(row));
		LaowuVideoRow(dst, src, n, opacity);
		assert(dst[-1] == 0x5a5a && dst[n] == 0x5a5a);
		for (unsigned int i = 0; i < n; i++) {
			u16 color = Reference565(src[i]);

			if (opacity != 255)
				color = LaowuMix(0x5a5a, color, opacity);
			assert(dst[i] == color);
		}
	}
}

static void CheckEdges(void)
{
	size_t page = sysconf(_SC_PAGESIZE);
	u8 *map = mmap(NULL, 3 * page, PROT_NONE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
	assert(map != MAP_FAILED && page >= 360 * sizeof(u32));
	u32 *begin = (u32 *)(map + page), *end = (u32 *)(map + 2 * page);

	assert(mprotect(begin, page, PROT_READ | PROT_WRITE) == 0);
	for (unsigned int i = 0; i < page / sizeof(u32); i++)
		begin[i] = i * 0x9e3779b9U;
	assert(mprotect(begin, page, PROT_READ) == 0);
	/* 两次分别贴住左、右保护页。n 为 0 时 end 本身不可读。 */
	for (unsigned int n = 0; n <= 360; n++) {
		CheckRow(begin, n, 255);
		CheckRow(end - n, n, 255);
	}
	for (unsigned int a = 0; a <= 255; a++)
		CheckRow(end - 359, 359, a);
	assert(munmap(map, 3 * page) == 0);
}

int main(void)
{
	u32 src[256];
	u16 dst[256];

	CheckEdges();
	/* 覆盖全部 24 位颜色，并改变被忽略的最高字节。 */
	for (u32 base = 0; base < (1U << 24); base += 256) {
		for (u32 i = 0; i < 256; i++)
			src[i] = (i << 24) | base | i;
		LaowuVideoRow(dst, src, 256, 255);
		for (u32 i = 0; i < 256; i++)
			assert(dst[i] == Reference565(base | i));
	}
	return 0;
}
C
cc -Wall -Werror -O2 -fsanitize=undefined,bounds -fno-sanitize-recover=all \
	-I"$src" "$work/check.c" -o "$work/check"
"$work/check"
echo "主机 RGB565 全色、裁剪边界和透明度检查通过"

if ! command -v "$arm_cc" >/dev/null || ! command -v qemu-arm >/dev/null; then
	echo "缺少 $arm_cc 或 qemu-arm，跳过 ARM926 检查。" >&2
	exit 0
fi
"$arm_cc" -Wall -Werror -Os -marm -march=armv5te -I"$src" -S \
	"$work/check.c" -o "$work/check.s"
# 避免误用 C 回退路径而得到通过结果。
grep -Fq '!, {r3-r10}' "$work/check.s"
grep -Fq '!, {r3, r5, r7, r9}' "$work/check.s"
"$arm_cc" -marm -march=armv5te -static "$work/check.s" -o "$work/check-arm"
qemu-arm -cpu arm926 "$work/check-arm"
echo "ARM926 RGB565 汇编、全色、裁剪边界和透明度检查通过"
