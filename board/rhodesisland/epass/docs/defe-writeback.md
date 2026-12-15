# HSD 和 Laowu 双屏的 DEFE 独立回写（0040）

实验模式保留 LCD 的 DRM 接口和原应用。TV OUT 继续独占 DEBE 和 TCON1，显示 PAL 终端。根据[全志 F1C200s 用户手册 v1.0 第 196–206 页](https://linux-sunxi.org/images/2/21/Allwinner_F1C200s_User_Manual_V1.0.pdf#page=196)，DEFE 的帧控制寄存器可以选择只写 DRAM。驱动设置 bit 11，使用原来的缩放系数和 BT.601 矩阵，把一层 NV12 缩放并转换为紧密排列的 32 位 ARGB。DEFE 的回写地址以字节为单位，与 [DEBE 抓帧](debe-capture.md) 的位地址不同。两者分开申请缓冲，使用 DRM 主设备的 DMA 地址。

## 能力和代价

- 每次 DRM 提交最多有一层 NV12 走 DEFE。其余图层仍按原有顺序合成，CPU 负责把回写结果转换成 RGB565、处理透明度、叠加界面和电量图标，最后由 DDMA 送到 TCON0。无需改变应用或占用第二个 DRM master。
- 支持线性和 Allwinner MB32。源图从 (0,0) 开始，宽高须为 16 到 2048 的偶数。行距不超过 4096 字节。线性地址和行距按 4 字节对齐，MB32 按 32 字节对齐。输出宽 16 到 360 且为 4 的倍数，高 16 到 640。每个方向允许缩小或放大最多 16 倍。可在 LCD 边缘裁掉超出屏幕的部分。现有 DRM 缓冲检查仍生效，必须能给 CPU 映射。
- 不满足条件的层沿用软件路径。硬件自检或运行失败时停用 DEFE，当前提交仍会尝试软件合成。DEFE 重用一块 929792 字节的连续 DMA 缓冲。等待和额外的内存读写可能抵消加速收益。LCD 仍使用单缓冲，存在撕裂和掉帧风险，实测前没有帧率结论。

## 板端验证

按面板选择 `screen=hsd_dual` 或 `screen=laowu_dual` 并传入 `sun4i_tcon.writeback=1`。启动时先把 64×64 的 MB32 红蓝白黑测试图回写成 32×32，确认硬件空闲、首尾像素 alpha 为 255、四个色块中心正确、末尾保护字完好，才允许视频层使用 DEFE。每帧等待回写最多约 30 ms，检查忙标志、首尾和保护字。该检查不能发现所有内部坏点。

用串口 root shell 在同一段视频播放期间做对照。先记下两次状态，关闭加速后看同一场景，最后重新自检。

```sh
cd /sys/class/graphics/fb0/device || exit 1
cat defe_writeback
sleep 2
cat defe_writeback
echo 0 > defe_writeback
sleep 2
cat defe_writeback
echo 1 > defe_writeback
cat defe_writeback
```

| 字段 | 读法 |
| --- | --- |
| ready、tests | 1 表示已通过自检并启用。tests 记录实际发起的自检次数。已启用时写 1 不重复测试。 |
| frames、skipped | frames 持续增加才能确认视频在走回写。skipped 记录尝试转换但条件不匹配的次数。纯菜单或已关闭时两者可保持不变。 |
| faults、error | 故障计数及最近错误码。超时为 -110，测试图不符为 -84，保护字改变为 -75。重新启用成功后 error 清零。 |
| status、irq、pinned | 最近的硬件状态及中断寄存器快照。pinned=1 表示停机与复位均无法确认安全，缓冲保留到重启。 |
| wb_us、compose_us、peak_us | 最近一次视频回写耗时、最近一次整帧合成耗时及合成耗时峰值，单位为微秒。合成耗时包含回写等待，关闭后 wb_us 会保留旧值。 |

若出现错误，保存状态和 `dmesg`。写 0 可关闭加速并尝试释放缓冲，保持双屏。删除命令行中的回写参数并重启会同时关闭 DEBE 抓帧入口。另见[双屏 DRM 限制](dual-drm.md)。

## 离线回归

仓库根目录运行 `board/rhodesisland/epass/tests/defe-writeback.sh`。脚本提取构建目录里的任务筛选、测试图、轮询和混合代码，用模拟寄存器检验成功、空帧、超时、颜色错误、越界、尾像素缺失和回退分支。主机启用 UBSan，有交叉编译器和 qemu-arm 时再跑 ARM 版。实际寄存器配置、时钟、颜色和带宽仍须上板确认。

## HSD 实机自检返回 -84（0043）

HSD 0.6 启动时出现过 `DEFE writeback disabled (-84, status=00000021 irq=000004ff)`。此处 -84 表示已经检查回写首尾和保护字，但红、蓝、白、黑四个中心采样至少有一个不符。驱动会退回软件合成，所以此错误和 LCD 是否真的收到像素需要分别检查。

[全志用户手册第 196 页](https://www.thirtythreeforty.net/posts/trying-the-f1c200s/Allwinner_F1C200s_User_Manual_V1.1.pdf#page=196) 明确横纵都是四抽头，系数寄存器见[第 210–211 页](https://www.thirtythreeforty.net/posts/trying-the-f1c200s/Allwinner_F1C200s_User_Manual_V1.1.pdf#page=210)。原来水平滤波沿用 A 系列的八抽头表，拆成两组各 32 个字。回写路径现在按亮度和色度各自的水平、垂直比例选取四抽头系数，每组写 32 个字。先确认 CPU 拿到系数 RAM，写完后清访问位并等待硬件接管，再启动回写。普通单屏 DRM 的原始系数流程保持不变。

颜色校验标准保持不变。若再报 -84，串口会先打印 `DEFE bars R=... B=... W=... K=...`，用于判断颜色顺序、亮度和地址是否异常。运行 `board/rhodesisland/epass/tests/defe-coefficients.sh` 检查自检使用的四组地址、每相位系数和及两种超时，再运行 `board/rhodesisland/epass/tests/defe-writeback.sh` 检查启动位和软件回退。两项都是离线检查。

## HSD 单屏的合成耗时和视频读回（0047）

旧版 0.6 板播放 loop_1.mp4 时，app_360 打开了 Cedrus 的 /dev/video0 和 /dev/media0，约 2.2 秒内 video-codec 中断增加 60 次。同时 DEFE 回写自检失败，frames 为 0，CPU 逐像素读取 NV12、转色并叠加菜单，compose_us 约 266000。这两个计数对应不同处理阶段，VE 中断数不能直接当作屏幕显示帧数。

单屏使用 [LCD 专用模式](lcd-only.md)。DEFE 回写的是 32 位颜色，LCD 需要 RGB565。对不透明视频每次复制最多 32 个像素到 CPU 缓存再转色，剩余像素和带透明度的图层仍走原逐点计算。读回范围限制在裁剪后的区间。

在 /sys/class/graphics/fb0/device/defe_writeback 中观察下列字段。

- commits 记录结束的合成次数，包含无视频的提交。可将两次读数的差除以实际间隔估算合成吞吐量。
- video_us 是最近一帧成功执行 DEFE 的时间。该次没有使用 DEFE 时为 0，wb_us 保留最近一次尝试的数据。
- compose_us 包含视频回写、其他图层、写入 LCD 缓冲和调度等待。减去 video_us 只能估算回写以外的总耗时，不能单独代表菜单耗时。

测试脚本 defe-writeback.sh 会在主机及可用的 qemu-arm 上逐一比对宽度 0 到 360 的颜色和两端保护值。
