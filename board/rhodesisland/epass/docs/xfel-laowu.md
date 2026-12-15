# 用 xfel 和 DFU 刷写归档的 Laowu 双屏固件

以下命令在包含 images、SHA256SUMS 和 xfel-laowu.py 的备份目录执行。板号 0.6 是示例，必须按实际硬件替换。Linux 主机需要 xfel、dfu-util 和相应 USB 权限。仅连接一台进入 FEL 的 ePass。

```sh
# 只检查归档并预览命令，不访问 USB
python3 xfel-laowu.py nand 0.6

# 实际刷写时，按目标介质二选一
python3 xfel-laowu.py nand 0.6 --flash
python3 xfel-laowu.py sd 0.6 --flash
```

按仓库 flash.py 的信箱格式，脚本生成 Mostima_ 头以及以 NUL 结束的 device_rev、screen=laowu_dual。xfel 初始化 DDR、写入并读回比对信箱和 u-boot.bin，执行内存中的 U-Boot。之后由 dfu-util 顺序写入 uboot、boot、rootfs，并发出 DFU_DETACH。不要直接运行仓库根目录 flash.py，其示例默认是另一块屏并启用了清用户数据。

NAND 模式重写引导、环境、内核和根文件系统。环境地址由当前版本 U-Boot 决定，为 0xE0000。SD 模式会重写插入设备的卡的 MBR、引导程序和前两个分区，退出 DFU 时写入 env.txt。两者均使用 flags=0，不请求清空用户数据或强制全片擦除。旧环境自定义参数会被替换，若原分区布局不同仍有数据丢失风险。请先备份设备数据，写入期间不可断电。校验涵盖主机文件与 FEL 内存，未做闪存回读。

## 回写实验归档

在含 `images/env-laowu-wb.txt` 和新版脚本的回写归档目录执行。脚本会核对启动配置及待用的镜像文件，`--writeback` 把 `extracmd=sun4i_tcon.writeback=1` 加入信箱。实际板号仍由参数指定。以下使用 0.6 举例。

```sh
# 校验文件并预览回写模式，无 USB 操作
python3 xfel-laowu.py nand 0.6 --writeback

# 确认目标介质后只执行一条
python3 xfel-laowu.py nand 0.6 --writeback --flash
python3 xfel-laowu.py sd 0.6 --writeback --flash
```

省略 `--writeback` 可用同一份新内核刷写软件双屏模式。旧备份目录的脚本及内核仅支持软件双屏。如需完全恢复旧固件，进入旧备份目录使用文档开头的命令。两者都会重写目标介质上的引导和系统分区。

上板后核对 `cat /proc/cmdline` 和 `lcd-ddma status`，确认出现 `defe_writeback` 和 `debe_capture`。离线测试可在构建目录运行 `python3 board/rhodesisland/epass/tests/xfel-laowu.py`。测试拦截所有 USB 命令，仅覆盖主机流程。
