# Laowu 屏 TCON0 直连实验驱动

`0035-suniv-tcon-ddma-fb.patch` 在 Linux 5.4.99 的 shirogane 目录增加独立的
`suniv-lcd-ddma` 驱动，由 `CONFIG_SHIROGANE_TCON_DDMA=y` 内建。
仅绑定 `srgn,suniv-laowu-ddma`。依赖 [suniv 专用 DMA 补丁](suniv-lcdc-ddma.md)。
原有 DRM 驱动仍然编译，其他屏不必切换。

## 取数与时序

```text
/dev/fb0 的连续 RGB565 缓冲区
  → DDMA，源地址递增，LCDC 请求 2
  → TCON0 FIFO1，SRC_SEL = 2
  → RGB565 引脚、像素时钟、行场同步
  → ST7701
```

驱动从 `srgn,panel-init` 指向的节点读取 `srgn,panel-timing`。沿用
Laowu 的 360×640、水平 84/6/78、垂直 16/4/9 和 `srgn,swap-b-r`。
TCON 模块时钟设为 288 MHz，除以 12 输出 24 MHz。按 528×669 总时序
计算约 67.94 Hz。DEFE、DEBE、图层混合和 8080 命令模式均不参与扫描。

固定 I/O 目的地址暂用 TCON 基址加 0x64，即 0x01c0c064。
[全志 F1C200s 用户手册 v1.2](https://mangopi.org/_media/allwinner_f1c200s_user_manual_v1_2.pdf#page=186)
第 5.1.5.15 节明确了 DMA 565 数据源。第 5.1.5.23 节只把 0x64 定义为 CPU 模式写端口。
专用 DMA 是否忽略目的地址仍需实机验证。[0041](suniv-lcdc-ddma.md) 将 FIFO 两端改为 32 位。0045 经 HSD 实测后改为内存端四字突发、LCD 端单次传输。
本驱动没有把接口切到 8080 模式。

## 核验

默认图案由 CPU 在启动 DMA 前生成一次。由左到右是白、黄、青、绿、品红、红、蓝、黑，
顶端 4 行红色，底端 4 行蓝色。每行 720 字节，每帧 460800 字节，RGB565 小端，
左上角起逐行存放。支持 write 和 mmap，单缓冲更新可能撕裂。没有硬件多图层、缩放、
YUV 转换、调色板、垂直翻转、DRM page flip 或 panic 画面。

在测试机串口中检查以下内容。

```sh
cat /proc/fb
dmesg | grep -Ei 'ddma|tcon|st7701'
for i in 1 2 3 4 5; do cat /sys/class/graphics/fb0/device/scanout; sleep 1; done
```

预期看到 `suniv-ddma`，`ctl` 低两位为 2、bit 23 为 1、bit 31 为 1，
`dclk=24000000`。多次观察 `line` 和 `residue` 是否变化，关注 `underflow`。
`dma=1` 仅代表 DMAengine 认为传输在进行。行号在变化但剩余字节一直不动时，
优先核实 LCDC 请求、目的端口和传输宽度。色条错位时核实 FIFO 欠载和每帧字节数。

可将一帧 360×640 的原始图像写入 `/dev/fb0` 更新画面。以下操作仅改显存，
重启后恢复色条。

```sh
cat /tmp/frame.rgb565 > /dev/fb0
```

验证范围为源码、补丁应用和交叉编译。实际出图、色序、时序及负载稳定性尚未在板上确认。
