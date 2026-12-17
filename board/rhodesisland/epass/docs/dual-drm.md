# Laowu 双屏 DRM 与 PAL 输出（0037）

双屏模式保留原 sun4i-drm 的 card0、面板连接器、四个 plane、GEM/PRIME、原子提交及 LCD 垂直同步。app_360、quick_start 和 system_maintenance 无须切换设备。硬件只有一套 DEBE，TV 端独占它。LCD 的各层改由 ARM 在 atomic_flush 内按 normalized_zpos 从下往上逐行合成，使用缓存行暂存后一次写入 DDMA 的 RGB565 显存。LCD 只使能 TCON0 VBlank，合成结束才挂起翻页事件。TV 不获取 DRM master。

依据 [F1C200s User Manual v1.2](https://linux-sunxi.org/images/5/56/Allwinner_F1C200s_User_Manual_V1.2.pdf) 的 5.1.5.15、5.1.5.28 和 3.2.5.23，TCON0 可选 DMA，TCON1 的数据源不含 DMA。保留 RGB 引脚映射，TCON0 在 216 MHz 下给 HSD 双屏使用 /14，Laowu 双屏使用 /9。TV 保持 27 MHz 再 /2。复用 sun4i_tv 的 PAL 625 行模式和 [双屏专用 DAC 设置](tv-dac.md)，使用 [F1C 的 DEBE 输出颜色转换](tv-csc.md)。若时钟、DDMA 或帧缓冲初始化失败，驱动会回收已分配资源并在 dmesg 报错。

支持原程序用到的 RGB565、ARGB8888、ARGB1555、C8、NV12，以及 XRGB8888、RGB888。支持源裁剪、屏幕边缘裁剪、最近邻缩放、全局和像素透明度、线性和 Allwinner MB32 NV12。NV12 采用 BT.601 限幅转换，分块缓冲必须有充足的整块填充。C8 沿用 /sys/kernel/debe_palette/palette。只写映射或调色板而不提交 DRM 帧时，变化等下一次提交才会显示。双屏时停用原来直接改写 DEBE 的 panic 图。0038 把电量光标移到 LCD 软件合成路径。

## 验证

在仓库根目录构建内核后运行 `board/rhodesisland/epass/tests/dual-pixels.sh`。测试从实际构建目录提取逐行合成函数，检查分块边界、裁剪、叠加、调色板、缩放和颜色。它无法验证硬件取数、隔行同步和带宽。实机请检查 dmesg 中的 dual LCD、/proc/fb、/sys/class/graphics/fb0/scanout 和原应用的视频与菜单叠加。连续播放期间切换菜单并在电视输入，确认两个画面独立。

软件合成有 CPU 成本，颜色量化、单缓冲撕裂和掉帧需实测。DDMA 端口地址仍是实验假设。仅 srgn,dual-display 设备树启用此路径，普通 laowu 仍用原硬件图层。

## 保留电量图标（0038）

双屏模式继续通过 /sys/kernel/battery_hwc 使用原电量守护进程和图案。驱动为 LCD 右上角的 64×64 像素保留一份未叠加背景（8 KiB），图层提交时逐行更新。静态菜单没有新提交时，电量与充电状态变化仍可单独重画这块区域。关闭图标会还原最近的背景。两种更新使用同一把锁，解除绑定时先断开显存引用。双屏模式的更新不访问 TV 的硬件光标寄存器。

dual-pixels.sh 会用实际图案代码测试电量从满到空、背景更新、隐藏图标后整幅画面还原。普通 laowu 仍使用 DEBE 硬件光标。

## C8 叠加层合成（0046）

LCD 逐行合成时，每次有可见 C8 图层的 DRM 提交只取一次调色板快照。在已有的 256 项副本里预先算好 RGB565 并保留 8 位透明度。各层可以使用不同的全局透明度。应用仍按原来的 ARGB8888 格式读写 `/sys/kernel/debe_palette/palette`。

水平 1∶1 且全局透明度为 255 时，驱动按对齐的 32 位字读取连续的四个索引，首尾不足四字节或未对齐的部分逐字节处理。只有第 0 项完全透明时，才跳过全零的一组。其他透明项也保留下层像素。水平缩放或全局透明度较低时，继续按原来的定点坐标和透明度公式逐像素合成。

运行 `board/rhodesisland/epass/tests/dual-pixels.sh` 可将输出与原逐像素算法对照。测试覆盖 360×640 全透明层、非透明的第 0 项、非对齐行距、边缘裁剪、小数坐标、缩放和不同的透明度。主机测试启用 UBSan，有交叉编译器和 qemu-arm 时也会运行 ARM 版。全屏透明用例统计的是模拟读取次数，无法据此推算板端帧率。实机可用相同视频分别打开和关闭菜单，在 `defe_writeback` 可用时记录 [compose_us 和 wb_us](defe-writeback.md)，两项分别是整帧合成和其中的视频回写耗时。

## 跳过全透明图层（0048）

HSD 的 app_360 转场结束后可保留一个全屏 C8 图层，alpha 为 0。板上同时读到该层仍有帧缓冲，应用每 400 次提交的平均间隔约 118 毫秒。旧代码在混合时才判断透明度，每帧仍逐点读取 230400 个索引。

现在在计算图层裁剪范围后，使用和混合器相同的 8 位透明度。高 8 位全零或完全在屏外的图层不请求 CPU 访问、不读调色板、不启动回写，其他图层保持原顺序。DRM 中的图层、缓冲引用、位置与翻页事件都保留，透明度恢复后下一次提交即可重新显示。dual-pixels.sh 检查 0、255、256、65535 四种边界和完全离屏的矩形。
