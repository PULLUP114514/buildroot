# 双屏启动时的 LCD 取数检查（0042）

原 HSD 0.6 启动日志显示 ST7701 初始化完成、TCON0 已选 RGB565 和 app_360 启动。控制寄存器 `ctl=800001e2` 不能证明像素已经送到 LCD。0041 修改了[传输宽度和时钟门控](suniv-lcdc-ddma.md)，本补丁在打开电视前检查取数。

启动时先给 LCD 一帧时间稳定，再用变间隔采样读取 TCON0 当前行和 DDMA 剩余字节数。每轮 32 次比较，最多两轮。样例字段如下。

```text
LCD probe lines=32 residue=8192..452608 changes=32 wraps=3 underflow=0
```

`lines` 为行号变化次数，`residue` 为剩余字节范围，`changes` 为剩余量变化次数，`wraps` 为剩余量回升次数。行号至少变化两次、剩余量至少变化三次并回升至少一次才进入双屏。欠载位仅记录，不能单独证明持续欠载或颜色正确。采样依据为[用户手册第 115 页](https://www.thirtythreeforty.net/posts/trying-the-f1c200s/Allwinner_F1C200s_User_Manual_V1.1.pdf#page=115)及[第 194–195 页](https://www.thirtythreeforty.net/posts/trying-the-f1c200s/Allwinner_F1C200s_User_Manual_V1.1.pdf#page=194)。

两次均未通过时，本次启动会先停 DMA、释放 LCD 帧缓冲及独占时钟，再注册原有 DRM 硬件图层，让 DEBE 直接驱动 LCD。此时不启用 PAL、fb1 或写回。屏幕配置保持不变，下次启动重新探测。独立彩条模式只打印检查结果，便于观察故障。内存申请失败等其他错误依旧沿用原路径报错。

在串口执行 `dmesg | grep -E 'LCDC DDMA|LCD probe|LCD DDMA stalled|dual LCD|DEFE'`。若 `cat /sys/module/sun4i_tcon/parameters/lcd_fallback` 输出 Y，表示已退回 LCD 单屏。双屏时 `lcd-ddma status` 另显示全局控制寄存器、TV 行号及欠载位。启动检查不监控运行中途的停顿，也无法识别像素内容或接线问题。

在主机执行 `board/rhodesisland/epass/tests/lcd-probe.sh`，模拟正常、无 DMA 请求、无重装、无时序、第二轮恢复及资源清理。需实机确认实际显示。
