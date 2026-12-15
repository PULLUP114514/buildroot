# ePass 转场结束后叠加层还留在屏幕上

HSD 上曾观察到宽 360 像素的叠加层应移至 `CRTC_X=-360`，实际停在 `-270`。此时仍有 90 列落在屏幕内。检查转场时还需同时核对 `alpha`，它决定叠加层是否透明。

## 同一属性被多次写入

`app_360` 的 `src/driver/drm_warpper.c` 中，显示线程逐层取出队列里的坐标和透明度更新，逐条调用 `drmModeAtomicAddProperty`，最后统一调用一次 `drmModeAtomicCommit`。因此同一图层的 `CRTC_X`、`CRTC_Y` 和 `alpha` 都可能在一次请求里被写多次。

libdrm 2.4.100 的 `xf86drmMode.c` 只按对象 ID 和属性 ID 排序。相同键在 `qsort` 中的先后顺序没有保证，musl 可能把旧值排到最后。另外，原来的去重循环用 `memmove` 删除一项后继续递增下标，三个以上的连续重复项会有遗漏。

[ePass 的 libdrm 补丁](../package-patches/libdrm/0001-atomic-keep-the-last-property-write.patch)在提交时给请求副本中的有效项按当前位置编号。这样合并请求或回退游标后，编号仍与最终写入顺序一致。对象和属性 ID 相同时按编号升序排列，再顺序扫描，每组对象和属性只保留最后一项。不同对象的同名属性互不影响，原请求可以继续使用。

补丁由 ePass 的 `BR2_GLOBAL_PATCH_DIR` 单独加载。它作用于此板使用 libdrm 原子提交的程序，包括普通单屏、DDMA 单屏和双屏配置。原应用、libdrm 公共接口和内核 ioctl 格式保持不变。

## 构建和离线回归

已有构建目录需先确认 `.config` 中有 `BR2_GLOBAL_PATCH_DIR="board/rhodesisland/epass/package-patches"`。如原 libdrm 已完成打补丁步骤，先备份其构建目录中的手工修改，再执行 `make -j16 libdrm-dirclean`。随后在仓库根目录构建并检查。

```sh
make -j16
grep atomic-keep-the-last-property-write output/build/libdrm-2.4.100/.applied_patches_list
board/rhodesisland/epass/tests/atomic-properties.sh
```

脚本从实际源码提取请求管理、排序和提交逻辑，在主机启用 UBSan。若存在交叉编译器和 `qemu-arm`，还会用 ARM musl 运行同样的测试。默认路径下已有 `output/target/usr/lib/libdrm.so.2` 时，再动态加载该目标库检查一次。也可将一份独立的 libdrm 源码目录作为参数传入，此时只检查源码。测试模拟 ioctl，检查传给内核的对象、属性、数值、标志和用户数据，不打开显示设备。

| ARM musl 模拟请求 | 原版提交结果 | 修复后 |
| --- | --- | --- |
| 同一图层依次写入两组坐标和透明度，X 从 -270 到 -360 | X 为 -270 | X 为 -360 |
| 另一图层也写 X，叠加层更新两次并回退游标丢弃第三次更新 | 叠加层 alpha 为 32896（128 × 257） | 叠加层 alpha 为 65535（255 × 257） |
| 同一图层写入三组 X、Y、alpha | 留下 6 项 | 仅 3 项 |

离线测试还覆盖空请求、复制、合并和超过 300 组更新。实机验证时反复执行进入和退出转场，观察应离屏的图层是否完全消失，并核对最终坐标与透明度。离线结果只能确认提交内容，无法确认屏幕显示效果。
