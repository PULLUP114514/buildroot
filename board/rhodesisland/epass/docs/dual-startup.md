# DDMA 单屏和双屏启动与诊断

HSD 选择 `screen=hsd_dual`，Laowu 选择 `screen=laowu_dual`。使用[单屏 DDMA 镜像](hsd-dual-image.md)时，内核命令行带有 `sun4i_tcon.lcd_only=1`。S01app 仍启动首次向导和原有 app_360，SD 挂载、电量图标和 USB 服务保持原样。

`lcd-ddma` 先检查 TCON 的 `srgn,dual-display` 属性，再读 `/sys/module/sun4i_tcon/parameters/` 下的两个标志。旧内核缺少标志时按 N 处理。只有独立彩条模式才会让 `lcd-ddma active` 返回成功并跳过原应用。

| lcd_fallback | lcd_only | LCD | lcd-ddma dual 与电视终端 |
| --- | --- | --- | --- |
| N | Y | DDMA 单屏，自动尝试 DEFE 回写 | 返回 1，跳过电视终端 |
| N | N | DDMA 双屏，回写由 writeback 参数控制 | 返回 0，启动电视终端 |
| Y | 任意 | [开机取数检查](lcd-probe.md)未通过，回退至 DEBE 硬件合成 | 返回 1，跳过电视终端 |

单屏时用 `lcd-ddma status` 区分两种结果。出现 `LCD-only DRM with DDMA` 时，检查 `/proc/fb` 只有 fb0，并在播放 NV12 视频时对比两次 `defe_writeback` 计数。出现 `LCD DDMA stalled` 时，查看 `dmesg` 中的 LCD probe 记录。两种情况均不应有 fb1 和 tv-basic 进程。可在仓库根目录执行 `python3 board/rhodesisland/epass/tests/lcd-ddma.py`，用临时设备树和 sysfs 测试启动判断。

## 双屏检查

S16tvbasic 在双屏配置下后台等待 fb1 最多十秒，然后启动 /usr/bin/tv-basic。等待不会阻塞 LCD 主界面。S15battery_hwcd 在双屏下继续运行，内核在 LCD 上合成电量图标。普通启动不启用电视终端。

串口执行 lcd-ddma status 可检查帧缓冲和 LCD 状态。用 pidof app_360 与 pidof tv-basic 检查进程，首次向导期间 LCD 运行 quick_start。输入 `echo '?6*7' > /run/tv-basic.in` 应只在电视显示 42。运行完整示例见 [BASIC 快速试跑](tv-basic.md#快速试跑)。若设备出现较晚可执行 `/etc/init.d/S16tvbasic restart`，不需要重启主应用。

在双屏模式下，`lcd-ddma status` 也会显示设备树中的红蓝交换设置。HSD ST7701 应为 `disabled`，对应 `ctl` 的 bit 23 清零。Laowu 应为 `enabled`，对应 bit 23 置位。可用这两项对照检查实际加载的屏幕配置和 TCON0 控制寄存器。HSD 双屏应看到 `dclk=15428571`，Laowu 双屏应看到 `dclk=24000000`。若偏移随播放变化，参照 [HSD 扫描时钟检查](hsd-dual.md)。

启用回写实验后，root 运行 `lcd-ddma status` 还会显示可读的 `defe_writeback` 和 `debe_capture` 状态。它只读计数器，不会发起抓帧或分配新缓冲。在视频播放中重复执行，比较 [DEFE 的 frames 和 faults](defe-writeback.md)。[DEBE 抓帧](debe-capture.md) 需单独手动触发。
