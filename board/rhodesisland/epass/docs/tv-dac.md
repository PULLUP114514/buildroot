# ePass 双屏 PAL 输出与 DAC 设置

HSD ST7701、0.6 板和外接 PAL/NTSC 自适应显示器的实测表明，TVE 的 DAC0 取值会影响接收端能否锁定。补丁 0052 让双屏专用的 `LaowuPalInit` 使用 `0x433810a1`。这个完整取值来自 [F1C 的 TVE 驱动](https://github.com/nminaylov/F1C100s_projects/blob/master/f1c100s/drivers/src/f1c100s_tve.c#L7-L13)。实测只隔离到了这个寄存器，各附加位的独立作用尚未验证。

普通 suniv DRM 仍使用 `0x03380001`。A10 仍设置多路 DAC 映射。HSD 与 Laowu 的双屏模式共用这条 PAL 路径，本次实机使用 HSD。补丁未修改 LCD 时序、DEFE 回写、PAL 色度增益或 TCON1 同步参数。

## 2026-12-17 实机对照

以 FEL 在 RAM 中运行，NAND 保持只读。外接屏接好后，用串口读取寄存器，用 USB 摄像头同步记录两块屏幕。

| 操作 | 接收屏和板上现象 |
| --- | --- |
| 原 DAC0 值，保留 0051 的 DEBE 颜色转换 | TV 黑屏。TCON1 行周期中位数 63.997 µs，场周期 19.965 ms。fb1 标题和 `?6*7` 的结果行校验正确。 |
| 使用参考 DAC 和编码参数，随后切换参考时序 | 两组均能看到 BASIC。切换 TCON1 内部测试色后字符消失。 |
| 恢复原时序、编码参数与 DAC0 | TV 再次黑屏。 |
| 只将物理地址 `0x01c0a008` 改为 `0x433810a1` | TV 恢复 BASIC，LCD 继续播放。单独重启 tv-basic 后仍有画面。 |

## 复核方法

在已应用补丁的仓库根目录执行 `board/rhodesisland/epass/tests/tv-dac.sh`。脚本用驱动中的模式表和配置函数模拟三种硬件配置，核对两条 suniv 路径只在 DAC0 上有差异。已有构建树需先使内核源码包含 0052，再运行 `make -j16 linux-rebuild` 和 `make -j16`。

在双屏板上执行以下只读检查。预期有 `suniv-ddma`、`epass-tv` 两个帧缓冲，TVE 三个值依次为 `0x00000001`、`0x07010001`、`0x433810a1`。运行 `app_360` 与 `tv-basic` 的同时还要在外接屏确认能看到字符。

```sh
cat /proc/fb
devmem 0x01c0a000
devmem 0x01c0a004
devmem 0x01c0a008
pidof app_360
pidof tv-basic
```

[0.6 硬件设计](https://github.com/rhodesepass/hardware/tree/jlc0.6) 中，U4 第 72 脚直连 J2 第 4 脚。正看元件面、USB 口朝下时，J2 位于右下角，靠芯片的一排从左到右为 3V3、TVO、TVI、SDA、GND。背面丝印方向相反。视频线中心接 TVO，屏蔽层接 GND。内部扫描计数和显存校验见 [TCON1 检查](tv-timing.md)。
