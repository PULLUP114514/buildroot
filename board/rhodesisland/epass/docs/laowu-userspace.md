# Laowu DMA 测试模式的用户空间

`/usr/sbin/lcd-ddma active` 读取运行中设备树的 TCON compatible。即使探测失败，
也能识别实验模式，不会退回反复启动依赖 DRM 的应用。

- S01app 仍处理 SD 挂载，但不运行 quick_start、app_360 或 app_720，也不会写首次启动完成标志。
- S00dramqos 只保留 VE 设置，跳过 DE 的 DRAM 优先级调整。S15battery_hwcd 不启动 DEBE 硬件光标电量服务。
- S99usbaio 跳过等待图形应用的循环，沿用原 USB 服务启动过程。依赖图形应用交互的功能在此模式下不可用。
- 使用普通 `screen=laowu` 或其他屏时沿用原逻辑。

测试机上执行 `lcd-ddma status` 可间隔 100 ms 读取五次
[扫描诊断](laowu-tcon-ddma.md)。没有选择实验模式和已选择但驱动未就绪会得到不同提示。
该命令只读，测试图不会被覆盖。若要持续观察可重复运行。

已用 BusyBox sh 和两种实际合并后的 compatible 字节串检查模式判断，
用模拟的 sysfs 文本检查未就绪分支及五次采样。未在真实设备启动服务。
