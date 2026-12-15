# Laowu 的两种启动配置

| 启动环境 | U-Boot | Linux |
| --- | --- | --- |
| `screen=laowu` | ST7701 初始化及原开机图 | 原 DRM 多图层显示 |
| `screen=laowu_dma` | 保留 ST7701 初始化，跳过 DE 开机图 | TCON0 专用 DMA 色条和可写的 /dev/fb0 |

`laowu_dma.dts` 包含原 `laowu.dts`，复用同一块屏的指令、时序和红蓝交换。
新 overlay 在 FIT 中使用独立的 `fdt-screen-laowu_dma` 节点。它将 TCON0
交给 [实验驱动](laowu-tcon-ddma.md)，停用 display-engine、DE 前端、后端和
simple-panel。独立的 ST7701 初始化节点仍由 U-Boot 处理。跳过 splash 可避免
启动阶段打开 DEBE、占用 splash 显存及传入 `clk_ignore_unused`。

SD 卡在第一分区的 env.txt 中选择屏幕，保留实际板号，例如 0.6 板使用

```ini
device_rev=0.6
screen=laowu_dma
```

恢复原模式只需将屏幕改回 `laowu` 后重启。NAND 使用原来的引导环境选择屏幕。
不能将这个 RGB 面板配置用于 p0.1 的 SSD2828 桥接屏。

更新本模块时需要重建 U-Boot，确保新环境编入二进制，并更新配套的 DTB FIT、内核及根文件系统。
本次检查了 U-Boot 内嵌的 splash 分支，并将两种 overlay 各自与 0.1、0.2、0.3、0.5、0.6
的基础 DTB 合并。检查覆盖时序、初始化指令一致性、TCON 绑定、专用 DMA 请求号和 DE 状态。
设备树可合并不代表这些实物组合都已验证。
