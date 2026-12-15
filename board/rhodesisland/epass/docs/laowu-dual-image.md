# Laowu 双屏实验镜像

构建后使用 `output/images/sd_laowu_dual.img`。整卡镜像为 306 MiB，默认板号 0.6，启动分区选择 `screen=laowu_dual`。首次上板前请核对 device_rev。普通 sd_image.img 保持 HSD，sd_laowu_dma.img 保持独立彩条测试。三者共用启动程序、内核、设备树集合和根文件系统。

已构建过旧版的目录需让 Buildroot 重新应用内核补丁。先保留自己在 output/build 下的临时改动，再重建 Linux、U-Boot 和工具包。新构建目录选用原 ePass 配置直接运行 make -j16 即可。

```sh
make -j16 linux-dirclean
make -j16 uboot-rebuild
make -j16 epass-test-rebuild
make -j16
python3 board/rhodesisland/epass/tests/dual-image.py
python3 board/rhodesisland/epass/tests/tv-basic.py
board/rhodesisland/epass/tests/dual-pixels.sh
```

镜像检查会读取两种 Laowu 整卡镜像、检查 FAT、比对正常镜像的非启动分区、核对 FIT 和 SquashFS 文件。上板时参考 [启动与诊断](dual-startup.md)、[BASIC 输入](tv-basic.md) 和 [合成与限制](dual-drm.md)。离线验证无法代替真实 LCD 和电视测试。
