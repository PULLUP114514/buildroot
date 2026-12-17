# ARM926 不透明视频行转 RGB565（0050）

HSD 和 Laowu 共用的 `LaowuVideoRow` 在图层透明度 `s->alpha >> 8` 等于 255 时调用 `SunivPack565`。它将 [DEFE 回写](defe-writeback.md)的每个 32 位像素转换为 RGB565，取红、绿、蓝通道的高 5、6、5 位，忽略最高字节。其他透明度继续逐点调用 `LaowuMix`。图层位置、裁剪及回写失败后的软件回退均保持原有逻辑。

## 读取范围

合成器传入裁剪后的源起点、目标起点和可见宽度。源按 4 字节对齐，目标按 2 字节对齐。小端 ARMv5TE/TEJ 的 ARM 指令模式下，如果目标地址还差 2 字节才对齐到 4 字节，先转换一个像素。剩余部分每满 8 个像素，用 `ldmia` 读 8 个源字，在寄存器中打包，再用 `stmia` 写 4 个目标字。尾部不足 8 个像素时逐个转换，长度为 0 时不读写。其他架构和 Thumb 模式使用 C 实现。

## 离线验证

在仓库根目录运行以下命令。参数是已应用 0050 的内核源码根目录，省略时默认使用 `output/build/linux-5.4.99`。两个脚本仅在临时目录中编译测试程序。

```sh
board/rhodesisland/epass/tests/arm-pack565.sh output/build/linux-5.4.99
board/rhodesisland/epass/tests/defe-writeback.sh output/build/linux-5.4.99
```

- `arm-pack565.sh` 在主机开启 UBSan 和数组边界检查，逐一核对全部 16,777,216 种 RGB 颜色。另以不可访问的内存页夹住只读源页，分别将行首和行尾贴近保护页，遍历 0 到 360 像素宽度，对两种目标对齐方式检查颜色及两端保护值。宽度 359 时另测全部 256 档透明度。
- 有 `output/host/bin/arm-linux-gcc` 和 `qemu-arm` 时，脚本检查生成的汇编中是否包含批量读写的寄存器列表，再执行 `qemu-arm -cpu arm926`。可通过环境变量 `ARM_CC` 指定其他支持 ARMv5TE 静态链接的交叉编译器。若显示跳过 ARM926，仅主机测试通过。
- `defe-writeback.sh` 额外验证 DEFE 模拟回写、自检失败、软件回退及颜色混合。

上述检查不能测出板上 DRAM 访问耗时或显示帧率。实机对照时应保持片源、图层及显示模式一致，确认 `defe_writeback` 的 `frames` 持续增加，再比较相同时间内的 `commits` 增量和多次采样的 `compose_us`、`video_us`。两项耗时之差还包含其他图层和 LCD 缓冲写入。
