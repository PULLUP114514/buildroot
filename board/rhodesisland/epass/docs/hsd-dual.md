# HSD ST7701 双屏启动配置

在启动环境中选择 `screen=hsd_dual`。这一配置对应现有的 `hsd` 360×640 RGB 屏，其他型号如 `hsd_nv3052` 和 p0.1 的 SSD2828 桥接屏不适用。保留实际板号，不要叠加 `ext=cvbs`。

`hsd_dual.dts` 继承 `hsd.dts` 的 ST7701 初始化序列、面板类型和时序。两个 RGB 屏通过 `dual-rgb.dtsi` 共用 TCON0 专用 DMA、TCON1 PAL 输出以及时钟、复位和 TV 编码器连接。U-Boot 继续初始化面板，跳过占用 DEBE 的开机图。恢复原单屏时改回 `screen=hsd`。

| 项目 | HSD 双屏 | Laowu 双屏 |
| --- | --- | --- |
| ST7701 标称时钟、水平总长 | 24 MHz、528 | 24 MHz、528 |
| 双屏 DDMA 像素时钟 | 216 MHz / 14 ≈ 15.43 MHz | 216 MHz / 9 = 24 MHz |
| LCD 扫描刷新率 | 约 43.61 Hz | 约 67.94 Hz |
| 垂直前沿、同步、后沿 | 16、4、10 | 16、4、9 |
| 总行数 | 670 | 669 |
| TCON0 红蓝交换 | 关闭 | 开启 |

DDMA 从 `srgn,panel-init` 指向的节点读取时序。HSD 的 `TCON0_BASIC2` 预期为 `0x053c000d`，低位按同步加后沿再减一编码。双屏不会从普通 DRM 模式重新写 TCON0。LCD 运行原 `app_360`，电视显示 PAL 576i 的 RhodeIsland ePass basic 终端。回写模式再传入 `extracmd=sun4i_tcon.writeback=1`。

首次增加 HSD 启动配置时，已有构建目录要先执行 `make -j16 uboot-rebuild` 更新内嵌环境，再执行 `make -j16`。用 `python3 board/rhodesisland/epass/tests/dual-overlay.py` 检查两套屏幕配置在 0.1、0.2、0.3、0.5、0.6 基础设备树上的合并结果。测试覆盖初始化指令、时序、红蓝交换、时钟、DMA 请求号、显示引擎和 TV 编码器归属。若只构建了内核，请继续打包以同时更新 `hsd_dual.dtbo`。旧覆盖层缺少分频属性，内核会沿用九分频。

## HSD 左右回卷与扫描分频（0053）

2026-12-17 在 0.6 板上以 FEL 启动 HSD 双屏，NAND 保持只读。播放 app_360 并启用 VE、DEFE 回写和 PAL 输出。用同一张 fb-test 图案检查 LCD，第一次看到蓝、绿、红，继续播放后左边出现红色，蓝边卷到了中间。固定移动水平同步位置无法消除这种随时间变化的错位。

在 LCD 消隐期的第 4 到 21 行读取同一条 `scanout` 记录中的行号与剩余字节数。原 24 MHz 配置下多次读到 118724、126916、135108、143300。相邻值相差 8192 字节，按 RGB565 计算等于 11 行再多 136 像素。扫描进度与 DMA 帧首失去对齐。运行时改为十四分频后，后续多次读数保持在 143300。已经积累的偏移仍在，需从帧首启动。

0053 通过 `hsd_dual.dts` 的 `srgn,ddma-clock-div = <14>` 在启动 LCD 前设置 TCON0，按所选分频检查寄存器回读。水平前沿、同步、后沿仍为 84、6、78，垂直三个值仍为 16、4、10。启动探测等待至少 24 ms，覆盖一帧约 22.93 ms 的新周期。TV 的 27 MHz 和 13.5 MHz 时钟保持原值。普通 HSD 硬件合成、Laowu 双屏及单屏 DDMA 均沿用各自的分频。代价是 HSD 双屏扫描刷新率由 67.84 Hz 降至 43.61 Hz，应用提交帧率另计。

### 复核

从新内核和配套设备树启动，在串口执行以下命令。持续播放时可间隔几秒运行多次，检查同一消隐区间的读数有没有整块跳变。忙碌时可能漏采，不要把活动行的剩余字节数直接相减。

```sh
cat /sys/class/graphics/fb0/scanout
awk 'BEGIN {
    f="/sys/class/graphics/fb0/scanout"
    for (n=0; n<460; n++) {
        if ((getline s < f) <= 0) exit 1
        close(f)
        split(s,b," ")
        split(b[3],line,"=")
        split(b[6],count,"=")
        y=line[2]+0
        if (y>=4 && y<=21 && count[2]!=last) {
            print y,count[2]
            last=count[2]
        }
    }
}' </dev/null
```

主机执行 `board/rhodesisland/epass/tests/lcd-probe.sh` 和 `python3 board/rhodesisland/epass/tests/dual-overlay.py`，分别核对分频选择、异常回收和各版设备树。电视端的独立检查见 [PAL DAC 实测](tv-dac.md)。

### 加载新内核和设备树后的实测

同一台 0.6 HSD 在 RAM 中重启，回读校验内核、测试设备树和临时 U-Boot 一致。启动后直接读到 `TCON0_DCLK=0x8000000e`、`TCON0_BASIC1=0x020f0053`、`TCON0_BASIC2=0x053c000d` 和 `TVE_DAC0=0x433810a1`，无需串口调寄存器。TV 自动显示 BASIC，TCON1 行周期中位数 63.998 µs，场周期约 19.97 ms。

暂停原应用后在 fb0 显示 fb-test，摄像头确认左蓝、中绿、右红，上下边框完整。恢复播放后，从开机 84.45 秒到 151.99 秒，六次消隐期采样都是 460740 字节，DEFE 计数从 1313 增至 2780，约 21.72 次合成/秒，VE 中断从 3678 增至 7733。到开机 328 秒仍读到 460740，回写故障数为 0。播放时仍读到过 `underflow=1`。这些观测能验证本次测试期间没有再次出现明显回卷，不能保证在任何负载下都不欠载。
