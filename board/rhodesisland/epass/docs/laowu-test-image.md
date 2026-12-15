# Laowu 测试镜像

在当前板级配置下，`make -j16` 额外生成 `output/images/sd_laowu_dma.img`。
它是 306 MiB 的整卡镜像。普通 `sd_image.img` 和 DFU 的 `bootfs.vfat` 默认仍为 HSD。
两份整卡镜像共用相同的 U-Boot、设备树 FIT、内核和根文件系统，
只在测试镜像第一分区替换 env.txt 和 README.txt。

## 使用

1. 核实板号。测试镜像默认 `device_rev=0.6`、`screen=laowu_dma`。其他板号请在首次启动前更正第一分区 env.txt，保留文件末尾换行。
2. 实验模式会跳过启动图和常规界面。Linux 起来后预期看到八条竖色带，上红下蓝。串口执行 `lcd-ddma status` 读五次状态。
3. 检查完毕后把第一分区 env.txt 中的屏幕改回 `screen=laowu` 重启，继续使用原图形应用。无需更换整卡镜像。

若已有旧版本的 Buildroot 输出目录，普通增量构建不会自动重放新的 Linux 补丁。
确认没有需要保留的临时内核源码修改后，可以只重建相关包。

```sh
make -j16 linux-dirclean
make -j16 uboot-rebuild
make -j16
```

可在主机上检查启动配置，无需挂载或连接设备。

```sh
mtype -i output/images/sd_laowu_dma.img@@1048576 ::env.txt
mtype -i output/images/sd_image.img@@1048576 ::env.txt
```

本次已检查测试镜像的 FAT、内嵌 FIT 和普通镜像的逐段一致性，核对根文件系统中
的启动脚本。未对测试机进行写入或启动验证。

- [启动选择与设备树](laowu-boot.md)
- [LCD 驱动、时序及尚待确认的硬件假设](laowu-tcon-ddma.md)
- [DDMA 通道配置](suniv-lcdc-ddma.md)
- [服务及串口诊断](laowu-userspace.md)
