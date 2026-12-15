# 双屏启动与诊断

保留 S01app、首次向导、原有 app_360、SD 挂载和 USB 服务。lcd-ddma active 只在独立彩条模式返回成功。lcd-ddma dual 通过 TCON 设备树属性判断双屏模式，不依赖 probe 是否成功。

S16tvbasic 在双屏配置下后台等待 fb1 最多十秒，然后启动 /usr/bin/tv-basic。等待不会阻塞 LCD 主界面。S15battery_hwcd 在双屏下继续运行，内核在 LCD 上合成电量图标。普通启动不启用电视终端。

串口执行 lcd-ddma status 可检查帧缓冲和 LCD 状态。用 pidof app_360 与 pidof tv-basic 检查进程，首次向导期间 LCD 运行 quick_start。输入 `echo '?6*7' > /run/tv-basic.in` 应只在电视显示 42。若设备出现较晚可执行 `/etc/init.d/S16tvbasic restart`，不需要重启主应用。

启用回写实验后，root 运行 `lcd-ddma status` 还会显示可读的 `defe_writeback` 和 `debe_capture` 状态。它只读计数器，不会发起抓帧或分配新缓冲。在视频播放中重复执行，比较 [DEFE 的 frames 和 faults](defe-writeback.md)。[DEBE 抓帧](debe-capture.md) 需单独手动触发。
