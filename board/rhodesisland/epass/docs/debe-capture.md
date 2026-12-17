# HSD 和 Laowu 双屏的 DEBE 抓帧试验

[全志 F1C200s 用户手册 v1.0，第 230–231 页](https://linux-sunxi.org/images/2/21/Allwinner_F1C200s_User_Manual_V1.0.pdf#page=230) 的 5.3.5.33 至 5.3.5.35 描述了 DEBE 回写。双屏时 DEBE 的正常输出是电视画面。WB_ONLY 清零时回写同一份输出，置位时会绕过 LCD/TV 控制器。驱动始终保持 WB_ONLY 为零，保留 PAL 输出。此试验能检查 TV 合成结果，无法同时用这一个后端给 LCD 生成另一组图层。

## HSD 上的风险

2026-12-17 在 HSD 0.6 板上用 RAM 启动双屏回写版，播放期间触发一次 `echo 1 > debe_capture`，只返回了触发前的状态。随后 LCD 停帧，UART 和 USB 诊断口均无响应，手动复位后恢复。该轮还调过 TVE 和 DEBE 寄存器，尚未隔离具体原因。不要在日常使用的设备上触发此操作。正常双屏及 DEFE 视频回写不会自动触发 DEBE 抓帧。

排查电视黑屏时可改用[只读查看行场时序及核对 BASIC 像素](tv-timing.md)。

## 实验室复现步骤

使用带回写补丁的内核，按面板选择 `screen=hsd_dual` 或 `screen=laowu_dual`，内核命令行加入 `sun4i_tcon.writeback=1`。待 TV 显示 BASIC 后，在板端以 root 运行下列命令。抓取期间请仅使用一个读写进程，避免其他进程提前释放快照。

```sh
cd /sys/class/graphics/fb0/device || exit 1
cat debe_capture
if echo 1 > debe_capture; then
    cat debe_capture
    cat debe_frame > /tmp/tv.argb && wc -c /tmp/tv.argb
else
    cat debe_capture
fi
echo 0 > debe_capture
```

写 1 同步发起一次抓取。驱动通过 DRM 主设备按需分配约 1.59 MiB 连续 DMA 内存（含保护页），检查当前显示尺寸和 32 位位地址范围，行宽写入 23040 位。写 0 释放内存。保留快照时再次写 1 返回 EBUSY。临时文件另需约 1.58 MiB 空间。若测试机内存紧张，可以只看状态后释放。

`ready=1 rows=576 error=0` 表示硬件的寄存器加载、启动和忙标志均已清除，且 576 行每个像素都改变了预填值，保护区未被改写。这只是缓冲完整性检查。手册的格式选择为小端 ARGB，输出长 1658880 字节。可把原始文件传到主机，用 `ffplay -f rawvideo -pixel_format bgra -video_size 720x576 /tmp/tv.argb` 初查画面。还需实机核对颜色、隔行场顺序、抓帧时的 TV 同步和 LCD 流畅度。

若 `rows=288` 或其他不完整行数，可能只回写了一场。预填的 0x5a5a5a5a 若恰好也是有效像素，也会保守地拒绝该帧。此时读取 debe_frame 返回 ENODATA。若 `allocated=1`，记录状态再写 0。若 `pending=1`，上次尚未确认 DMA 停止，写 0 会重新等待，仍超时则拒绝释放。不会通过强制复位 DEBE 中断电视输出。解绑时仍无法确认空闲的缓冲将保留到重启，避免正在写入的 DMA 内存被重新分配。

当前接口仅用于手动单帧诊断。尚未在 HSD 板上成功取得完整两场。

## 离线回归

在仓库根目录运行 `board/rhodesisland/epass/tests/debe-test.sh`。脚本从已应用补丁的 Linux 源码提取抓帧函数，在主机上用模拟寄存器和内存验证全帧、单场、无数据、保护区改写、地址及尺寸检查、硬件报错和超时后的释放时机。模拟测试无法判断真实 PAL 场时序和总线行为。
