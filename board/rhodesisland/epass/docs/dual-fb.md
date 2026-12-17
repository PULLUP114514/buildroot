# 双屏的两块显存（0036）

独立的 laowu_dma 仍由平台驱动取得寄存器、复位和时钟。双屏时由 sun4i 统一管理 TCON，调用 LaowuStart 传入已有映射，避免第二个驱动复位整块控制器。此时要求上游 216 MHz，HSD 双屏 DCLK 十四分频，Laowu 双屏九分频，诊断文件位于 /sys/class/graphics/fb0/scanout。独立测试仍用 288 MHz 十二分频和原有的 device/scanout。

LCD 的 RGB565 缓冲为 360×640，使用 DDMA 控制器的 DMA 地址空间。TV 缓冲为 720×576 RGB565，标识 epass-tv，使用 DRM 主设备的 DMA 地址空间，以匹配 DEBE 的地址偏移。两者合计占用约 1.24 MiB，另有页对齐开销。映射通过 dma_mmap_wc 建立，最后一个文件引用关闭后释放。停止时先停取数，再注销帧缓冲。

本补丁只提供分配与扫描接口。双屏由后续 sun4i 补丁和专用设备树启用。检查 /proc/fb 的两行标识和 scanout 的时钟、行号与下溢状态，DDMA 数据端口仍需上板确认。
