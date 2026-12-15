# Laowu 双屏回写实验镜像

使用包含回写补丁的内核，在仓库根目录运行 `make -j16`。若已构建过旧内核，先按[双屏镜像说明](laowu-dual-image.md)让 Buildroot 重新应用补丁。

新生成的 `output/images/sd_laowu_wb.img` 为 306 MiB 的整卡镜像。与同一轮构建的 `sd_laowu_dual.img` 共用 U-Boot、内核、设备树和根文件系统，仅修改启动分区的 env.txt 和 README.txt。默认 HSD、Laowu 彩条和原软件双屏镜像均不传回写参数。

## 启动和切换

首次启动前核对 SD 启动分区 env.txt 中的板号，不要叠加 `ext=cvbs`。实验镜像的默认配置如下。

```ini
device_rev=0.6
screen=laowu_dual
extracmd=sun4i_tcon.writeback=1
```

使用同版本软件双屏镜像也可自行添加该参数。已有 extracmd 时用空格追加到原行。若需恢复软件双屏，删除 `sun4i_tcon.writeback=1` 并重启，保留 `screen=laowu_dual`。切换回 LCD 单屏时另将 screen 改为 laowu。

## 验证

在构建主机运行 `python3 board/rhodesisland/epass/tests/dual-image.py` 检查四份镜像的启动配置、三种 Laowu 镜像的 FAT 内容以及启动分区以外的数据。

在设备串口 shell 运行 `cat /proc/cmdline`，确认存在 `sun4i_tcon.writeback=1`。这一步仅确认 U-Boot 传入了参数。播放 NV12 视频并切换菜单时，LCD 应继续运行原 DRM 应用，DEFE 尝试硬件转换与缩放，失败时回退软件合成。TV 仍显示 BASIC，DEBE 抓帧按需触发。硬件是否实际完成回写需结合驱动状态判断。

1. 串口执行 `lcd-ddma status`，确认有两个帧缓冲。播放视频时重复执行，检查 `defe_writeback` 的 `ready=1`、`frames` 增长和 `faults` 是否稳定。参阅 [DEFE 自检和开关](defe-writeback.md)。
2. 向电视发送 `echo '?6*7' > /run/tv-basic.in`，检查结果 42 是否只出现在电视，LCD 菜单和电量图标是否正常。
3. 依照 [DEBE 抓帧步骤](debe-capture.md) 手动抓取电视画面。记录完整行数、颜色和场序，再释放缓冲。抓帧不参与 LCD 合成。

LCD 的 DDMA 目的地址仍需实机验证。上板前保留一份可以启动的固件，另见[双屏 DRM 限制](dual-drm.md)。
