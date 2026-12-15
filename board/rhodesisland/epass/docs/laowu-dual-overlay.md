# 双屏启动配置

在 SD 启动分区 env.txt 中设置 `screen=laowu_dual`，保留与实机匹配的 device_rev。不要同时配置 `ext=cvbs`，它会把同一个 TV 编码器交给另一个 DRM 连接器。当前双屏选择 PAL 576i。

覆盖层继承 laowu 的 ST7701 初始化、面板兼容串、时序和红蓝交换。U-Boot 跳过 DE 开机图，仍初始化 ST7701。Linux 同时为 TCON 与 BE 选择双屏模式，保留 panel、FE、BE 和显示引擎的 DRM 设备图，TCON 驱动经 phandle 访问 TVE 寄存器。TVE 节点自身保持 disabled，避免重复绑定。

检查 /proc/device-tree/soc/lcd-controller@1c0c000/srgn,dual-display 是否存在。切换回 `screen=laowu` 后重启恢复硬件合成和开机图，`screen=laowu_dma` 为单独测试 DDMA 的彩条模式。切换配置无需修改应用文件。更新本功能需要配套的 U-Boot、设备树、内核和根文件系统。
