# 双屏 PAL 的 DEBE 颜色转换（0051）

双屏模式下，TV BASIC 向 `epass-tv` 写 RGB565，DEBE 输出给 TCON1 和 TVE 的数据需要转为限幅 YUV。HSD 实机原先读到 DEBE 模式寄存器为 `0x10000103`，输出颜色转换位为零。通用 A10 路径写了偏移 `0x9c0` 和 `0x9d0`，F1C 的 `0x950` 至 `0x97c` 仍为零。

根据 [F1C200s 用户手册 v1.2](https://linux-sunxi.org/images/5/56/Allwinner_F1C200s_User_Manual_V1.2.pdf) 第 5.3.5.1、5.3.5.43 至 5.3.5.54 节和 [F1C100s 的 TV 初始化示例](https://github.com/nminaylov/F1C100s_projects/blob/master/f1c100s/drivers/src/f1c100s_de.c#L233-L253)，在 `LaowuPalLayer` 里写入 12 个高半字的位 28 至 16，再置位 `MODCTL[5]` 并提交。三个输入分量的顺序为 G、R、B，系数按 1024 缩放，偏移按 16 缩放。只更新相应的位，保留输入路径的低半字。LCD 的 DDMA、DEFE、原 DRM 应用和普通单屏驱动保持原有接口。

在仓库根目录运行 `board/rhodesisland/epass/tests/tv-csc.sh`。测试用实际的驱动函数和模拟寄存器检查黑、白、红、绿、蓝的 BT.601 限幅值、图层地址和行距，以及关闭时的使能状态。

上板后确认 `cat /proc/fb` 同时有 `suniv-ddma` 和 `epass-tv`，再读以下寄存器。地址仅适用于 F1C 的这套双屏配置。

```sh
devmem 0x01e60800
devmem 0x01e60950
devmem 0x01e60954
devmem 0x01e6095c
```

预期第一项 bit 5 为 1，后三项的高半字依次是 `0204`、`0107`、`0100`。检查颜色需使用能锁定 PAL 的接收端。寄存器读回和显存内容只能验证数字路径。
