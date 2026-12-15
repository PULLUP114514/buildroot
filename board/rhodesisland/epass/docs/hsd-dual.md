# HSD ST7701 双屏启动配置

在启动环境中选择 `screen=hsd_dual`。这一配置对应现有的 `hsd` 360×640 RGB 屏，其他型号如 `hsd_nv3052` 和 p0.1 的 SSD2828 桥接屏不适用。保留实际板号，不要叠加 `ext=cvbs`。

`hsd_dual.dts` 继承 `hsd.dts` 的 ST7701 初始化序列、面板类型和时序。两个 RGB 屏通过 `dual-rgb.dtsi` 共用 TCON0 专用 DMA、TCON1 PAL 输出以及时钟、复位和 TV 编码器连接。U-Boot 继续初始化面板，跳过占用 DEBE 的开机图。恢复原单屏时改回 `screen=hsd`。

| 项目 | HSD 双屏 | Laowu 双屏 |
| --- | --- | --- |
| 像素时钟、水平总长 | 24 MHz、528 | 24 MHz、528 |
| 垂直前沿、同步、后沿 | 16、4、10 | 16、4、9 |
| 总行数 | 670 | 669 |
| TCON0 红蓝交换 | 关闭 | 开启 |

DDMA 从 `srgn,panel-init` 指向的节点读取时序。HSD 的 `TCON0_BASIC2` 预期为 `0x053c000d`，低位按同步加后沿再减一编码。双屏不会从普通 DRM 模式重新写 TCON0。LCD 运行原 `app_360`，电视显示 PAL 576i 的 RhodeIsland ePass basic 终端。回写模式再传入 `extracmd=sun4i_tcon.writeback=1`。

已有构建目录要先执行 `make -j16 uboot-rebuild` 更新内嵌环境，再执行 `make -j16`。用 `python3 board/rhodesisland/epass/tests/dual-overlay.py` 检查两套屏幕配置在 0.1、0.2、0.3、0.5、0.6 基础设备树上的合并结果。测试覆盖初始化指令、时序、红蓝交换、时钟、DMA 请求号、显示引擎和 TV 编码器归属。仍需上板核对颜色、第一行和最后一行、LCD 取数以及 PAL 同步。
