# 在用户命名空间中制作根文件系统

板级 `scripts/buildimage.sh` 对齐 Buildroot 的 `fs/common.mk`，导出
`FAKEROOTDONTTRYCHOWN=1`。这样即使用户命名空间没有映射 UID 0，
fakeroot 也能记录镜像内的属主，不需要对主机文件执行真实的 chown。

旧流程中有两个独立故障。

- 解包 rootfs.tar 和在 sdroot 内设置根属主时可能出现 `Invalid argument`。脚本现在遇错退出，清理可选旧文件时允许文件不存在。
- 解包与 mkfs.ubifs 分属不同 fakeroot 会话时，解包记录的非零 UID/GID 会丢失。现在两步在同一会话完成，保留各文件的权限和属主。SD 的 chown 和 mkfs.ext4 也共用会话。

## 复核方法

在已配置的工程根目录运行 `make -j16`，确认成功退出并出现 SD 整卡生成日志。可用以下只读检查验证 SD 两个文件系统和源目录权限。

```sh
cd output/images
fsck.fat -n bootfs.vfat
e2fsck -fn rootfs.ext4
debugfs -R 'stat /preinit' rootfs.ext4
tar --numeric-owner -tvf rootfs.tar | grep 'var/www'
unsquashfs -lln rootfs.squashfs | grep 'var/www'
```

在本机受限的用户命名空间中已完成打包。校验了 ext4 中 /preinit 为 0:0、0755，
并从 UBI 的 UBIFS 目录项和 inode 逐项对照 rootfs.tar 的属主和模式。
此前误打包为 0:0 的 /var/www 已恢复为 33:33。上述检查不包含硬件启动验证。
