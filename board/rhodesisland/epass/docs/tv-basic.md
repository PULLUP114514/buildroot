# RhodeIsland ePass basic

## 快速试跑

双屏启动后，等电视显示 `READY.`。在开发板的串口 Shell 里执行这一行即可试跑 [hello.bas](../examples/hello.bas)，无需重新编译或刷机。

```sh
printf '10 CLS\n20 PRINT "Hello, ePass!"\n30 PRINT 6*7\nRUN\n' > /run/tv-basic.in
```

电视显示以下三行，LCD 继续运行原应用。

```text
Hello, ePass!
42
READY.
```

再次运行只需执行 `echo RUN > /run/tv-basic.in`。如果只想算一道题，执行 `echo '?6*7' > /run/tv-basic.in` 即可，无需改动已有程序。

带行号的输入会替换同号语句，保留其他行。若终端中已有程序，先用 `LIST` 查看。确认可以丢弃后再用 `NEW` 清空。`CLS` 只清屏。

## 输入方式

`tv-basic` 只映射标识为 `epass-tv` 的 `/dev/fb1`（PAL 720×576、RGB565）。蓝色 40×25 终端空闲时只更新闪烁光标。

- **串口**保留 Linux 登录。将 BASIC 命令写入命名管道 `/run/tv-basic.in`，每条命令以换行结束。
- **键盘**可直接在 BASIC 中输入程序，逐行按回车，最后输入 `RUN`。程序使用首个支持 A、Z 和回车的 Linux 输入设备，支持美式键位、Shift、退格和热插拔。板载方向键不会被识别为键盘。CardKB 需另行启用对应 I²C 与 cardkb 覆盖层并加载驱动。

下面的示例演示变量和程序列表。

```sh
printf '10 LET A=7\n20 PRINT "Hello ePass"\n30 PRINT A*6\nLIST\nRUN\n' > /run/tv-basic.in
```

输入 HELP 查看指令。支持整数表达式、A 到 Z 变量、PRINT 或 ?、LET、CLS、REM、GOTO、END、RUN、LIST 和 NEW。单独输入行号删除该行。每行最多 95 个字符，程序最多 128 行，每次 RUN 最多执行 10000 步。程序存于内存，重启清空。这是小型 BASIC 子集，无 C64 ROM、磁盘或完整 BASIC V2 兼容性。

## 离线验证

在仓库根目录运行 `make -j16 epass-test-rebuild`，再运行 `python3 board/rhodesisland/epass/tests/tv-basic.py`。脚本用 qemu-arm 和目标 musl 加载器测试 ARM 二进制。程序的 --text 和 --ppm 模式从标准输入读取按键，到 EOF 输出字符屏幕或 PPM，无需显示设备。
