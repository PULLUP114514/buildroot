# 用 xfel 和 DFU 刷写 Laowu 或 HSD 双屏固件

以下命令在包含 `images/`、`SHA256SUMS` 和 `xfel-laowu.py` 的归档目录执行。板号 `0.6` 是示例，必须按实际硬件替换。脚本默认选择 Laowu，**HSD 屏必须加 `--screen hsd`**。不加 `--flash` 只校验归档并预览命令，不访问 USB。

## 选择屏幕和模式

这里的 HSD 指 360×640 的 ST7701 RGB 屏。`hsd_nv3052` 和 SSD2828 桥接屏需要各自的面板配置。

| 屏幕 | 模式 | 命令选项 | 归档中校验的启动配置 |
| --- | --- | --- | --- |
| Laowu | 软件双屏 | 省略或 `--screen laowu` | 兼容无配置文件的旧归档 |
| Laowu | 双屏回写 | `--writeback` | `images/env-laowu-wb.txt` |
| HSD | 软件双屏 | `--screen hsd` | `images/env-hsd-dual.txt` |
| HSD | 双屏回写 | `--screen hsd --writeback` | `images/env-hsd-wb.txt` |

预览时核对首行的介质、板号、屏幕和回写开关。HSD 双屏应显示 `screen=hsd_dual`，Laowu 双屏应显示 `screen=laowu_dual`。回写模式会加入 `extracmd=sun4i_tcon.writeback=1`。归档配置按默认板号 `0.6` 校验，最终写入的板号取自命令行。

```sh
# 预览 HSD 双屏回写和软件双屏
python3 xfel-laowu.py nand 0.6 --screen hsd --writeback
python3 xfel-laowu.py nand 0.6 --screen hsd

# 预览 Laowu 双屏回写和软件双屏
python3 xfel-laowu.py nand 0.6 --writeback
python3 xfel-laowu.py nand 0.6
```

## 实际刷写

先备份设备数据。Linux 主机需要 xfel、dfu-util 和相应 USB 权限。仅连接一台进入 FEL 的 ePass。选择 `nand` 或 `sd` 并预览，确认后在同一条命令末尾加 `--flash`。以下以 HSD 双屏回写为例，按目标介质只执行一条。

```sh
python3 xfel-laowu.py nand 0.6 --screen hsd --writeback --flash
python3 xfel-laowu.py sd 0.6 --screen hsd --writeback --flash
```

按仓库 flash.py 的信箱格式，脚本生成 Mostima_ 头以及以 NUL 结束的启动配置。xfel 初始化 DDR、写入并读回比对信箱和 u-boot.bin，执行内存中的 U-Boot。之后由 dfu-util 顺序写入 uboot、boot、rootfs，并发出 DFU_DETACH。不要直接运行仓库根目录 flash.py，其示例默认是另一块屏并启用了清用户数据。

NAND 模式重写引导、环境、内核和根文件系统。环境地址由当前版本 U-Boot 决定，为 0xE0000。SD 模式会重写插入设备的卡的 MBR、引导程序和前两个分区，退出 DFU 时写入 env.txt。两者均使用 flags=0，不请求清空用户数据或强制全片擦除。旧环境自定义参数会被替换，若原分区布局不同仍有数据丢失风险。请先备份设备数据，写入期间不可断电。校验涵盖主机文件与 FEL 内存，未做闪存回读。

## 验证

回写模式启动后用 `cat /proc/cmdline` 核对 `sun4i_tcon.writeback=1`，再用 `lcd-ddma status` 查看 `defe_writeback` 和 `debe_capture`。离线测试可在构建目录运行 `python3 board/rhodesisland/epass/tests/xfel-laowu.py`。测试拦截所有 USB 命令，仅覆盖主机流程。
