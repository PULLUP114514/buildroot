# RhodeIsland ePass basic

tv-basic 只映射标识为 epass-tv 的 /dev/fb1（PAL 720×576、RGB565），不打开 LCD 或 DRM。蓝色 40×25 终端使用自绘字形，空闲时只更新闪烁光标。通过首个包含 A、Z 和回车的 Linux 输入设备按美式键位输入，支持 Shift、退格、回车和热插拔。程序不独占键盘，板载方向键不会被识别为键盘。CardKB 需另行启用对应 I²C 与 cardkb 覆盖层并加载驱动。

也可以在串口 shell 将命令写入运行时 FIFO，保留原串口登录。引号内的字符会保留大小写。

在空白终端试跑 [hello.bas](../examples/hello.bas)，电视会显示问候语和 42。

```sh
printf '10 CLS\n20 PRINT "Hello, ePass!"\n30 PRINT 6*7\nRUN\n' > /run/tv-basic.in
```

下面的示例演示变量和程序列表。

```sh
printf '10 LET A=7\n20 PRINT "Hello ePass"\n30 PRINT A*6\nLIST\nRUN\n' > /run/tv-basic.in
```

输入 HELP 查看指令。支持整数表达式、A 到 Z 变量、PRINT 或 ?、LET、CLS、REM、GOTO、END、RUN、LIST 和 NEW。单独输入行号删除该行。每行最多 95 个字符，程序最多 128 行，每次 RUN 最多执行 10000 步。程序存于内存，重启清空。这是小型 BASIC 子集，无 C64 ROM、磁盘或完整 BASIC V2 兼容性。

## 离线验证

在仓库根目录运行 `make -j16 epass-test-rebuild`，再运行 `python3 board/rhodesisland/epass/tests/tv-basic.py`。脚本用 qemu-arm 和目标 musl 加载器测试 ARM 二进制。程序的 --text 和 --ppm 模式从标准输入读取按键，到 EOF 输出字符屏幕或 PPM，无需显示设备。
