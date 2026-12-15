# 双屏启动与诊断

保留 S01app、首次向导、原有 app_360、SD 挂载和 USB 服务。lcd-ddma active 只在独立彩条模式返回成功。lcd-ddma dual 检查 TCON 设备树属性和内核的 `lcd_fallback` 标志。如果[开机取数检查](lcd-probe.md)失败，`lcd-ddma status` 显示 LCD 已回到 DEBE 单屏，S16tvbasic 跳过电视终端。旧内核没有这个标志时仍按原设备树属性判断。

S16tvbasic 在双屏配置下后台等待 fb1 最多十秒，然后启动 /usr/bin/tv-basic。等待不会阻塞 LCD 主界面。S15battery_hwcd 在双屏下继续运行，内核在 LCD 上合成电量图标。普通启动不启用电视终端。

串口执行 lcd-ddma status 可检查帧缓冲和 LCD 状态。用 pidof app_360 与 pidof tv-basic 检查进程，首次向导期间 LCD 运行 quick_start。输入 `echo '?6*7' > /run/tv-basic.in` 应只在电视显示 42。若设备出现较晚可执行 `/etc/init.d/S16tvbasic restart`，不需要重启主应用。

在双屏模式下，`lcd-ddma status` 也会显示设备树中的红蓝交换设置。HSD ST7701 应为 `disabled`，对应 `ctl` 的 bit 23 清零。Laowu 应为 `enabled`，对应 bit 23 置位。可用这两项对照检查实际加载的屏幕配置和 TCON0 控制寄存器。两款屏均应看到 `dclk=24000000`。

启用回写实验后，root 运行 `lcd-ddma status` 还会显示可读的 `defe_writeback` 和 `debe_capture` 状态。它只读计数器，不会发起抓帧或分配新缓冲。在视频播放中重复执行，比较 [DEFE 的 frames 和 faults](defe-writeback.md)。[DEBE 抓帧](debe-capture.md) 需单独手动触发。
