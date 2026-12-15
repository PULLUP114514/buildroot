# HSD 单屏 DDMA 和双屏固件

适用于 [HSD ST7701 360×640 RGB 屏](hsd-dual.md)。默认使用 0.6 板，启动前核对 SD 启动分区 `env.txt` 的 `device_rev`。写入整卡镜像会覆盖卡上已有分区与数据，请先备份。若通过 USB 刷写 NAND 或 SD，参阅 [xfel 和 DFU 操作](xfel-laowu.md)，加上 `--screen hsd`。

| output/images 中的整卡镜像 | LCD | TV OUT |
| --- | --- | --- |
| sd_hsd_lcd.img | 原 DRM 应用，DDMA 输出，自动尝试 DEFE 回写一层 NV12 | 关闭，无 fb1 |
| sd_hsd_wb.img | 原 DRM 应用，尝试用 DEFE 回写一层 NV12，失败回退软件合成 | PAL 576i BASIC，可手动抓取 DEBE 画面 |
| sd_hsd_dual.img | 原 DRM 应用，使用软件合成 | PAL 576i BASIC |
| sd_image.img | 原 HSD 单屏硬件合成 | 关闭 |

这几份镜像均为 306 MiB，共用内核、设备树集合和根文件系统。单屏 DDMA 版的默认配置如下。

```ini
device_rev=0.6
screen=hsd_dual
extracmd=sun4i_tcon.lcd_only=1
```

单屏 DDMA 复用 `hsd_dual` 覆盖层。只需传入 `sun4i_tcon.lcd_only=1`，内核会自动尝试 DEFE 回写。自检失败或视频层不符合条件时，LCD 仍可用软件合成。若 LCD 取数检查失败，内核会回退至 DEBE 直接驱动 LCD。两种情况下电视均关闭。

Laowu 对应的整卡镜像是 `sd_laowu_lcd.img`，启动配置仅将 `screen` 改为 `laowu_dual`。两款面板均须使用支持 `lcd_only` 的内核和配套 U-Boot，旧内核可能忽略该参数并打开电视。不要添加 `ext=cvbs`。

如需切换模式，在 SD 启动分区修改 `env.txt` 并重启。保留 `screen=hsd_dual`，将单屏参数替换为 `sun4i_tcon.writeback=1` 即切到双屏回写，删除单屏参数即切到软件双屏。恢复原 HSD 硬件合成时删除这两个参数并改回 `screen=hsd`。

## 验证

在已配置 ePass 的仓库根目录执行 `make -j16`。若构建目录仍使用旧内核，先保存 `output/build/linux-5.4.99/` 下的手工修改，再执行 `make -j16 linux-dirclean` 清理该目录，让下次构建重新应用内核补丁。若 U-Boot 尚未支持 HSD 双屏覆盖层，还需执行 `make -j16 uboot-rebuild`。

构建完成后运行 `python3 board/rhodesisland/epass/tests/dual-image.py` 和 `python3 board/rhodesisland/epass/tests/dual-overlay.py`。两项测试会检查 U-Boot、FIT 内容、启动参数、设备树、分区与应用文件。

在实机串口输入以下命令。

```sh
cat /proc/cmdline
lcd-ddma status
cat /proc/fb
pidof app_360
pidof tv-basic
```

HSD 正常使用 DDMA 时应显示 `red/blue swap disabled`。[单屏 DDMA](lcd-only.md) 使用 `dclk=15428571`，双屏使用 `dclk=24000000`。检查菜单、视频叠加、电量图标及画面上下边缘。播放 NV12 视频期间两次查看 `lcd-ddma status`，根据 [DEFE 计数器](defe-writeback.md) 判断实际回写情况。

单屏 DDMA 应显示 `LCD-only DRM with DDMA`，只有 fb0，首次向导结束后有 app_360，无 tv-basic。若出现 `LCD DDMA stalled`，参阅[启动与诊断](dual-startup.md)。仅在双屏模式下执行 `echo '?6*7' > /run/tv-basic.in`，确认只有电视终端显示 42。[DEBE 抓帧](debe-capture.md) 只用于检查电视输出。

本版沿用原双屏实验的 DDMA 数据端口，实际取数、同步、色序和性能仍需上板验证。
