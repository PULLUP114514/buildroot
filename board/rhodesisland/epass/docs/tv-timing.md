# 只读检查 TCON1 的 PAL 行场时序

`tv-timing` 只验证芯片内部的数字扫描时序。即使行、场周期正常，也不能据此确认 TV 编码器、DAC、插座和线缆有可用的 CVBS 信号，或电视已经锁定画面。行场正常但接收屏黑屏时，参照 [双屏 PAL 的 DAC 设置与实机对照](tv-dac.md)。

## 编译与运行

在仓库根目录使用已有的交叉工具链单独编译。工具不随固件构建或安装。

```sh
output/host/bin/arm-linux-gcc -std=c11 -Os -s -Wall -Wextra -Werror \
    board/rhodesisland/epass/tools/tv-timing.c -o /tmp/tv-timing
```

将生成的文件复制到板上 `/tmp/tv-timing`，在 [HSD 或 Laowu 双屏](dual-startup.md)稳定运行时以 root 执行 `/tmp/tv-timing`，无需停止 LCD 应用或 `tv-basic`。采样时会忙轮询，可能短暂影响应用帧率。

程序先核对 ePass 与 TCON 设备树标识、寄存器范围、`srgn,dual-display` 属性，以及 `/sys/class/graphics/fb0/name` 为 `suniv-ddma`、`/sys/class/graphics/fb1/name` 为 `epass-tv`。任何一项不符都会在打开 `/dev/mem` 前退出。仅选择双屏设备树但实际处于 LCD 单屏或回退模式时也无法运行。

程序不打开 `/dev/fb0` 或 `/dev/fb1`。它通过 `O_RDONLY` 和 `PROT_READ` 映射物理地址 `0x01c0c000` 起的 4 KiB，只读偏移 `0x090` 的 TCON1 控制寄存器和 `0x0fc` 的调试寄存器，不写寄存器。控制寄存器的使能位和隔行位都置位后才开始计时。

## 判读

达到 50 个场间隔或经过 2 秒即停止采样。当前 PAL 模式的像素时钟为 13.5 MHz，每行 864 个时钟，每帧 625 行、两场。可按下表对照输出。

| 字段 | 含义 | PAL 参考值 |
| --- | --- | --- |
| `TCON1`、`last` | 采样前的控制寄存器、最后一次读到的调试寄存器 | 控制寄存器位 31、20 均为 1 |
| `highest_line` | 调试寄存器低 13 位的最大观测值，行号从 0 开始 | 约 312 |
| `median_field_us` | 位 28 相邻两次翻转之间的时间中位数 | 约 20000 微秒，即每秒 50 场 |
| `median_line_ns` | 同场进入第 35 行到第 235 行的耗时除以 200，再取中位数 | 约 64000 纳秒 |

括号内为各自的样本数。调度抢占可能导致漏采，遇到换场或行号回绕会丢弃尚未配对的行样本。退出码 0 表示两种周期都有样本，具体数值需自行对照。环境检查、映射或计时失败，以及任一周期没有样本时返回 1。传入额外参数时返回 2。

在主机执行 `board/rhodesisland/epass/tests/tv-timing.sh` 可离线验证双屏检查、模拟 PAL 计数、中位数、漏采与停扫超时。测试使用临时文件和模拟寄存器，不连接板卡。

## HSD 实机记录

2026-12-17 在 0.6 板上以 RAM 方式启动 `hsd_dual` 和 `sun4i_tcon.writeback=1`，LCD 运行原 `app_360`，TV 运行 `tv-basic`。运行本工具的一次结果如下。

```text
TCON1 80100160 last 8252003d highest_line 313
median_field_us 19968 (50 samples) median_line_ns 64000 (4 samples)
```

数字部分的另一项检查是核对 BASIC 实际像素。以本版本刚启动的空白终端为例，在板上运行下面的命令。它向 TV 终端输入一行，避开闪烁光标，并保持 LCD 内容独立。

```sh
dd if=/dev/fb1 bs=1440 skip=58 count=20 2>/dev/null | md5sum
echo '?6*7' > /run/tv-basic.in
sleep 1
dd if=/dev/fb1 bs=1440 skip=178 count=20 2>/dev/null | md5sum
```

实机读到的标题行和显示 42 的行分别为 `92ae1e9dbd512d79e4debf807ea70f3f` 和 `98758e54837c2783c7b8514638ac3627`，与同版本 BASIC 离线渲染的 RGB565 内容匹配。终端已经滚屏、修改过字体或已输入其他命令时，行号和校验值可能不同。
