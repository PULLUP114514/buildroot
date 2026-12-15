# 原 DRM 应用使用 DEFE 回写和 DDMA 单屏输出（0044）

HSD ST7701 和 Laowu 的 360×640 RGB 屏可分别使用 `sd_hsd_lcd.img` 和 `sd_laowu_lcd.img`。手工修改启动分区的 `env.txt` 时，保留实际板号，在下列 HSD 配置中按需将 `hsd_dual` 换为 `laowu_dual`。不要叠加 `ext=cvbs`。

```ini
screen=hsd_dual
extracmd=sun4i_tcon.lcd_only=1
```

`lcd_only` 仅对带 `srgn,dual-display` 的覆盖层生效。单屏会自动尝试 DEFE，额外传入 `sun4i_tcon.writeback=1` 也不会启动电视或 DEBE 抓帧。删除单屏参数后，`*_dual` 覆盖层恢复原来的双屏行为。若要恢复原硬件合成单屏，改用普通 `hsd` 或 `laowu` 并移除实验参数。旧内核可能忽略 `lcd_only`，请使用[配套镜像](hsd-dual-image.md)。

## 显示路径

保留 `/dev/dri/card0`、RGB 面板、四个 KMS 图层、原子提交和翻页事件。原有 `app_360` 无需改动。每次提交最多一层符合条件的 NV12 由 DEFE 缩放、转色并回写 ARGB。CPU 按图层顺序叠加菜单、字幕和电量图标，转换为 RGB565 写入 fb0。DDMA 循环将这一帧送入 TCON0。仅打开 TCON0 的垂直消隐中断。

TCON0 锁定自身的 216 MHz 模块时钟，驱动在启动 DDMA 前核对频率，单屏在 0049 中使用 14 分频，像素时钟约 15.43 MHz。单屏跳过 `tcon-ch1`、`tv-2x`、TV 编码器和 PAL 帧缓冲分配。DEBE 组件仍提供图层对象和寄存器访问，正常扫描时其启动位、输出和图层均关闭。

## 判断当前路径

在串口以 root 身份播放 NV12 视频，间隔几秒读取两次状态。

```sh
cat /proc/cmdline
dmesg | grep -E 'LCD probe|LCD DDMA|LCD only|DEFE'
lcd-ddma status
sleep 2
lcd-ddma status
```

| 观测结果 | 含义 |
| --- | --- |
| `LCD only fb0 216 MHz / 14 DDMA, DEBE and TV off`，仅有 `0 suniv-ddma` | LCD 启动取数检查通过。核对 `dclk=15428571` 和持续变化的 `residue`。 |
| `defe_writeback` 的 `ready=1` 且 `frames` 增长 | 自检成功且有 NV12 帧完成回写。静态菜单时计数可以不变。 |
| `DEFE writeback disabled` 或 `skipped` 增长 | DEFE 故障或该帧不满足条件，CPU 承担相应的转换，LCD 仍用 DDMA。详见[回写条件和诊断](defe-writeback.md)。 |
| `LCD DDMA stalled`，`lcd_fallback=Y` | [启动取数检查](lcd-probe.md)失败，先停止 DDMA 并释放时钟锁，再由 DEBE 直接驱动 LCD。此时没有 DDMA 的 fb0 和回写计数器。 |

上述单屏路径均不应出现 fb1、`debe_capture` 或 `tv-basic`。内存不足、时钟配置失败等其他错误会报告启动失败。启动探测无法确认实际颜色、稳定性及帧率，单缓冲仍有撕裂风险。

## 主机验证

在应用补丁后的仓库根目录运行 `board/rhodesisland/epass/tests/lcd-probe.sh`。脚本从内核源码提取实际启动、退出、时钟和中断选择函数，模拟两种覆盖层标志与回写开关组合、探测重试、失败回退及资源释放。另可运行 `tests/dual-pixels.sh`、`tests/defe-writeback.sh` 和 `tests/defe-coefficients.sh`（均位于 `board/rhodesisland/epass/` 下）。这些测试不访问硬件。

## HSD 0.6 实机记录（0049）

2026-12-15 在 HSD ST7701 上用 FEL 将内核与只读测试设备树写入内存并回读校验。NAND 只挂载原 rootfs，ubi0 的 ro_mode 为 1。使用 RAM 内的新版 libdrm 和原 app_360，应用目录的临时写入留在 tmpfs。未走完整的正常开机流程，未刷入 NAND。这里只验证 HSD。

- 播放内置的 384×640、60 fps H.264 素材。VE 的 Cedrus 解码器输出分块 NV12，DEFE 读取有效的 360×640，按 384 字节行距取数。读取 DEBE 的 MODCTL 和 TCON1_CTL 均为 0，只有 fb0。
- 在 24、21.6 MHz 观察到运动画面出现条纹，18 MHz 也出现过细线。单屏选择 216 MHz 除以 14，按 528×670 总时序计算约 43.61 Hz。双屏仍用 24 MHz。DRM 面板的标称模式保持原值，DDMA 实际时钟以 scanout 为准。
- 启动探测时行号和剩余字节数变化各 32 次，计数回升 3 次，underflow=0。播放时该标志曾为 1，不能保证没有瞬时欠载。最后一组连续九张 USB 摄像头截图未重现早先的大片条纹。
- 运行时间从 48.83 秒到 58.98 秒，DEFE frames 从 269 增至 489，commits 从 286 增至 506，合成速度约 21.7 帧/秒。VE 中断由 886 增至 1498。应用另一次 400 次提交的平均间隔为 46202 微秒。输入帧率、合成帧率和扫描刷新率是三个不同的量。
- 通过 [libdrm 属性去重修复](atomic-properties.md) 后，转场的 C8 图层移至 x=-360，底层视频不再被挡住 90 列，RGB565 菜单层仍可独立移动。[全透明图层](dual-drm.md)不参与合成。原 app_360 与构建目录中的应用逐字节校验值相同。
- FEL 初始化的 CPU 时钟为 408 MHz，DRAM PLL 为 312 MHz。正常启动的固件时钟配置不同。这些统计只反映这次 RAM 测试，不代表烧录后帧率，也没有覆盖长时间满负荷播放。
