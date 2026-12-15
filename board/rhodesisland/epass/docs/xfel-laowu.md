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
