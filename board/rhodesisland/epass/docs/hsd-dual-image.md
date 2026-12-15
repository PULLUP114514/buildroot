# HSD 双屏固件

适用于 [HSD ST7701 360×640 RGB 屏](hsd-dual.md)。默认使用 0.6 板，启动前核对 SD 启动分区 `env.txt` 的 `device_rev`。写入整卡镜像会覆盖卡上已有分区与数据，请先备份。若通过 USB 刷写 NAND 或 SD，参阅 [xfel 和 DFU 操作](xfel-laowu.md)，加上 `--screen hsd`。

| output/images 中的整卡镜像 | LCD | TV OUT |
| --- | --- | --- |
| sd_hsd_wb.img | 原 DRM 应用，尝试用 DEFE 回写一层 NV12，失败回退软件合成 | PAL 576i BASIC，可手动抓取 DEBE 画面 |
| sd_hsd_dual.img | 原 DRM 应用，使用软件合成 | PAL 576i BASIC |
| sd_image.img | 原 HSD 单屏硬件合成 | 关闭 |

两份 HSD 双屏镜像均为 306 MiB，共用内核、设备树集合和根文件系统。回写版的默认配置如下。

```ini
device_rev=0.6
screen=hsd_dual
extracmd=sun4i_tcon.writeback=1
```

保留 `screen=hsd_dual` 并删除回写参数，重启后即可对比软件双屏。恢复单屏时同时改为 `screen=hsd`。不要添加 `ext=cvbs`。仅可在包含 HSD 双屏覆盖层和配套 U-Boot 的固件上切换。

## 验证

在仓库根目录执行 `make -j16`。若旧版已编译，先执行 `make -j16 uboot-rebuild`。构建完成后运行 `python3 board/rhodesisland/epass/tests/dual-image.py` 和 `python3 board/rhodesisland/epass/tests/dual-overlay.py`。两项测试会检查 U-Boot、FIT 内容、启动参数、设备树、分区与应用文件。

在实机串口输入以下命令。

```sh
cat /proc/cmdline
lcd-ddma status
echo '?6*7' > /run/tv-basic.in
```

HSD 应显示 `red/blue swap disabled` 和 `dclk=24000000`。检查菜单、视频叠加、电量图标及画面上下边缘，确认仅电视终端显示结果 42。播放 NV12 视频期间两次查看 `lcd-ddma status`，根据 [DEFE 计数器](defe-writeback.md) 判断实际回写情况。[DEBE 抓帧](debe-capture.md) 只用于检查电视输出。

本版沿用原双屏实验的 DDMA 数据端口，实际取数、同步、色序和性能仍需上板验证。
