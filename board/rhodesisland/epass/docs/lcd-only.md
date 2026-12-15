# 原 DRM 应用使用 DEFE 回写和 DDMA 单屏输出（0044）

HSD ST7701 和 Laowu 的 360×640 RGB 屏可分别使用 `sd_hsd_lcd.img` 和 `sd_laowu_lcd.img`。手工修改启动分区的 `env.txt` 时，保留实际板号，在下列 HSD 配置中按需将 `hsd_dual` 换为 `laowu_dual`。不要叠加 `ext=cvbs`。

```ini
screen=hsd_dual
extracmd=sun4i_tcon.lcd_only=1
```

`lcd_only` 仅对带 `srgn,dual-display` 的覆盖层生效。单屏会自动尝试 DEFE，额外传入 `sun4i_tcon.writeback=1` 也不会启动电视或 DEBE 抓帧。删除单屏参数后，`*_dual` 覆盖层恢复原来的双屏行为。若要恢复原硬件合成单屏，改用普通 `hsd` 或 `laowu` 并移除实验参数。旧内核可能忽略 `lcd_only`，请使用[配套镜像](hsd-dual-image.md)。

## 显示路径

保留 `/dev/dri/card0`、RGB 面板、四个 KMS 图层、原子提交和翻页事件。原有 `app_360` 无需改动。每次提交最多一层符合条件的 NV12 由 DEFE 缩放、转色并回写 ARGB。CPU 按图层顺序叠加菜单、字幕和电量图标，转换为 RGB565 写入 fb0。DDMA 循环将这一帧送入 TCON0。仅打开 TCON0 的垂直消隐中断。

TCON0 锁定自身的 216 MHz 模块时钟，驱动在启动 DDMA 前核对频率，使用 9 分频输出 24 MHz。单屏跳过 `tcon-ch1`、`tv-2x`、TV 编码器和 PAL 帧缓冲分配。DEBE 组件仍提供图层对象和寄存器访问，正常扫描时其启动位、输出和图层均关闭。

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
| `LCD only fb0 24 MHz DDMA, DEBE and TV off`，仅有 `0 suniv-ddma` | LCD 启动取数检查通过。核对 `dclk=24000000` 和持续变化的 `residue`。 |
| `defe_writeback` 的 `ready=1` 且 `frames` 增长 | 自检成功且有 NV12 帧完成回写。静态菜单时计数可以不变。 |
| `DEFE writeback disabled` 或 `skipped` 增长 | DEFE 故障或该帧不满足条件，CPU 承担相应的转换，LCD 仍用 DDMA。详见[回写条件和诊断](defe-writeback.md)。 |
| `LCD DDMA stalled`，`lcd_fallback=Y` | [启动取数检查](lcd-probe.md)失败，先停止 DDMA 并释放时钟锁，再由 DEBE 直接驱动 LCD。此时没有 DDMA 的 fb0 和回写计数器。 |

上述单屏路径均不应出现 fb1、`debe_capture` 或 `tv-basic`。内存不足、时钟配置失败等其他错误会报告启动失败。启动探测无法确认实际颜色、稳定性及帧率，单缓冲仍有撕裂风险。

## 主机验证

在应用补丁后的仓库根目录运行 `board/rhodesisland/epass/tests/lcd-probe.sh`。脚本从内核源码提取实际启动、退出、时钟和中断选择函数，模拟两种覆盖层标志与回写开关组合、探测重试、失败回退及资源释放。另可运行 `tests/dual-pixels.sh`、`tests/defe-writeback.sh` 和 `tests/defe-coefficients.sh`（均位于 `board/rhodesisland/epass/` 下）。这些测试不访问硬件。
