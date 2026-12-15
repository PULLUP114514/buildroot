#!/bin/sh
# Inspect libdrm's actual DRM_MODE_ATOMIC payload without opening a DRM device.
set -eu
src=${1:-output/build/libdrm-2.4.100}
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

cat > "$work/atomic.c" <<'C'
#include <assert.h>
#include <errno.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#include "xf86drmMode.h"
static int CheckIoctl(int fd, unsigned long cmd, struct drm_mode_atomic *atomic);
C
sed -n '/^#define memclear(/p; /^#define VOID2U64(/p; /^#define U642VOID(/p' \
    "$src/xf86drmMode.c" >> "$work/atomic.c"
cat >> "$work/atomic.c" <<'C'
#ifdef CHECK_TARGET_LIB
/* Interpose libdrm's existing entry point in the dynamic ARM test. */
int drmIoctl(int fd, unsigned long cmd, void *arg)
{
    return CheckIoctl(fd, cmd, arg);
}
#else
#define drm_public
#define DRM_IOCTL CheckIoctl
C
sed -n '/^drm_public void \*drmMalloc(/,/^}/p; /^drm_public void drmFree(/,/^}/p' \
    "$src/xf86drm.c" >> "$work/atomic.c"
sed -n '/^typedef struct _drmModeAtomicReqItem/,/^drm_public int$/ {
        /^drm_public int$/!p
    }' "$src/xf86drmMode.c" >> "$work/atomic.c"
cat >> "$work/atomic.c" <<'C'
#endif
enum { Video = 1, Overlay = 2, X = 11, Y = 12, Alpha = 20 };
static int calls, failures, video;
static const char *scenario;

static int CheckIoctl(int fd, unsigned long cmd, struct drm_mode_atomic *atomic)
{
    const uint32_t *objects = U642VOID(atomic->objs_ptr);
    const uint32_t *counts = U642VOID(atomic->count_props_ptr);
    const uint32_t *props = U642VOID(atomic->props_ptr);
    const uint64_t *values = U642VOID(atomic->prop_values_ptr);
    unsigned int n = 0;

    calls++;
    assert(fd == -1 && cmd == DRM_IOCTL_MODE_ATOMIC);
    assert(atomic->flags == DRM_MODE_ATOMIC_TEST_ONLY);
    assert(atomic->user_data == VOID2U64(&calls));
    assert(atomic->count_objs == 1U + video);
    if (video) {
        assert(objects[0] == Video && counts[0] == 1);
        assert(props[0] == X && values[0] == 37);
        n++;
    }
    assert(objects[video] == Overlay);
    if (counts[video] != 3) {
        fprintf(stderr, "%s: expected 3 overlay properties, got %u\n",
                scenario, counts[video]);
        failures++;
        return 0;
    }
    assert(props[n] == Alpha && props[n + 1] == Y && props[n + 2] == X);
    if (values[n] != 65535 || values[n + 1] != 0 || values[n + 2] != (uint64_t)-360) {
        fprintf(stderr, "%s: expected alpha=65535 Y=0 X=-360, got %llu %lld %lld\n",
                scenario, (unsigned long long)values[n], (long long)values[n + 1],
                (long long)values[n + 2]);
        failures++;
    }
    return 0;
}

static void AddOverlay(drmModeAtomicReqPtr req, int x, int y, uint8_t alpha)
{
    assert(drmModeAtomicAddProperty(req, Overlay, X, (uint64_t)(int64_t)x) > 0);
    assert(drmModeAtomicAddProperty(req, Overlay, Y, (uint64_t)(int64_t)y) > 0);
    assert(drmModeAtomicAddProperty(req, Overlay, Alpha, alpha * 0x101U) > 0);
}

static void CheckCommit(drmModeAtomicReqPtr req, const char *name, int with_video)
{
    int before = calls, cursor = drmModeAtomicGetCursor(req);
    scenario = name;
    video = with_video;
    assert(!drmModeAtomicCommit(-1, req, DRM_MODE_ATOMIC_TEST_ONLY, &calls));
    assert(calls == before + (cursor != 0));
    assert(drmModeAtomicGetCursor(req) == cursor);
}

int main(void)
{
    drmModeAtomicReqPtr req = drmModeAtomicAlloc();
    drmModeAtomicReqPtr copy, tail;
    int cursor;
    assert(req);
    CheckCommit(req, "empty", 0);
    AddOverlay(req, -270, 0, 128);
    AddOverlay(req, -360, 0, 255);
    CheckCommit(req, "two updates", 0);
    copy = drmModeAtomicDuplicate(req);
    assert(copy);
    AddOverlay(copy, -360, 0, 255);
    CheckCommit(copy, "three updates", 0);
    drmModeAtomicFree(copy);

    drmModeAtomicSetCursor(req, 0);
    assert(drmModeAtomicAddProperty(req, Video, X, 37) > 0);
    AddOverlay(req, -270, 12, 128);
    AddOverlay(req, -360, 0, 255);
    cursor = drmModeAtomicGetCursor(req);
    AddOverlay(req, -45, 9, 0);
    drmModeAtomicSetCursor(req, cursor);
    CheckCommit(req, "rewound cursor", 1);
    for (int i = 0; i < 300; i++)
        AddOverlay(req, -i, i, i);
    tail = drmModeAtomicAlloc();
    assert(tail);
    AddOverlay(tail, -360, 0, 255);
    assert(!drmModeAtomicMerge(req, tail));
    CheckCommit(tail, "merge source", 0);
    drmModeAtomicFree(tail);
    CheckCommit(req, "merged request", 1);
    drmModeAtomicSetCursor(req, cursor);
    CheckCommit(req, "reused request", 1);
    drmModeAtomicFree(req);
    return failures != 0;
}
C

result=0
cc -Wall -Werror -O2 -fsanitize=undefined,bounds -fno-sanitize-recover=all \
    -I"$src" -I"$src/include/drm" "$work/atomic.c" -o "$work/atomic"
echo "Checking host libdrm atomic properties"
"$work/atomic" || result=1
if [ -x output/host/bin/arm-linux-gcc ] && command -v qemu-arm >/dev/null; then
    output/host/bin/arm-linux-gcc -Wall -Werror -Os -static \
        -I"$src" -I"$src/include/drm" "$work/atomic.c" -o "$work/atomic-arm"
    echo "Checking ARM libdrm atomic properties with qemu-arm"
    qemu-arm "$work/atomic-arm" || result=1
    if [ "$#" -eq 0 ] && [ -f output/target/usr/lib/libdrm.so.2 ]; then
        output/host/bin/arm-linux-gcc -Wall -Werror -Os -DCHECK_TARGET_LIB -Wl,-E \
            -I"$src" -I"$src/include/drm" "$work/atomic.c" -ldrm -o "$work/linked"
        echo "Checking the ARM shared library in output/target"
        qemu-arm output/target/lib/libc.so --library-path output/target/usr/lib:output/target/lib \
            "$work/linked" || result=1
    fi
fi
exit "$result"
