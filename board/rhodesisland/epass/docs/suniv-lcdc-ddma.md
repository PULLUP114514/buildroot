# suniv LCDC 专用 DMA

Linux 5.4.99 补丁 `0034-suniv-ddma-lcdc-continuous.patch` 为
`allwinner,suniv-f1c100s-dma` 增加一帧硬件循环。设备树使用
`dmas = <&dma 1 2>`，第一个参数选专用 DMA，第二个选 LCDC 请求线。
物理通道仍由 DMAengine 分配，不能把请求号当作物理通道号。

## 接口

- 客户端传入连续的 DMA 地址，方向为 `DMA_MEM_TO_DEV`，源和目的均为 4 字节、两端均为单次传输，源递增、目的固定。地址必须满足相应对齐。
- 调用 `dmaengine_prep_dma_cyclic` 时，缓冲区和周期必须等长，长度为 4 的正整数倍，至多 16 MiB。不要传 `DMA_PREP_INTERRUPT` 或依赖回调。停止并同步后才能释放缓冲区。
- `DDMA_CFG` 的 bit 29 使硬件循环，源 DRQ 为 SDRAM 1，目的 DRQ 为 LCDC 2。参数寄存器先试两端最小等待值。帧完成无需 CPU 重装地址。
- suniv 有四条普通通道，但专用通道的中断位从 16 起。修正两端编号映射，处理共享中断时只分发已使能的事件，避免音频中断误把 LCD 的挂起位当作完成通知。普通 DMA 的音频循环仍由旧分支处理。

寄存器依据见 [全志 F1C200s 用户手册 v1.2](https://mangopi.org/_media/allwinner_f1c200s_user_manual_v1_2.pdf#page=106) 第 3.6.7 节，尤其是中断表和 DDMA 配置、计数及参数寄存器。

## 验证边界

已在本项目补丁基线上以零模糊度应用并经 ARM 交叉编译。实机需要确认剩余计数随取数变化，长期运行不漂移，并在播放音频时检验两个 DMA 通道互不干扰。手册未明确给出 RGB 模式专用端口的地址语义和最优突发参数。

## HSD 蓝屏后的修改（0041）

原固件在 HSD 板上记录了 `ctl=800001e2`，只证明 TCON0 已选择 DMA 565。原先按每像素 16 位配置目的端、源端一次突发 4 个字。[F1C100s 裸机实例](https://whycan.com/t_5652.html) 的[寄存器配置截图](https://whycan.com/files/members/16688/%E9%97%AE%E9%A2%98.png) 特别指出两端均应为 32 位，使用单次传输。驱动和 DMAengine 现在同步采用这一组合，每次传送两个 RGB565 像素。显存格式和 460800 字节帧长不变，启动写入值为 `0xa2228201`，忙位为 1 时可读到 `0xe2228201`。

依据 [F1C200s 用户手册第 109 页](https://www.thirtythreeforty.net/posts/trying-the-f1c200s/Allwinner_F1C200s_User_Manual_V1.1.pdf#page=109)，连续传输时还应设置 DMA 控制器偏移 0x08 的 bit 16。现在第一个 LCD 循环启动时关闭自动门控，最后一个停止后恢复原门控位，保留其余优先级位。启动日志中的 `LCDC DDMA` 会打印读回值。主机运行 `board/rhodesisland/epass/tests/lcdc-ddma.sh` 检查配置和共享门控的启停，实际出图仍需上板验证。
