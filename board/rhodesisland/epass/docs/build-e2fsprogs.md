# e2fsprogs 1.45.6 在 uutils 主机上安装失败

在 Ubuntu 26.04 上，`mkdir --version` 输出 `mkdir (uutils coreutils) 0.10.0`。
e2fsprogs 1.45.6 的 configure 无法识别此前缀，退回到 `config/install-sh -c -d`。
递归安装进入 lib/et 后，该相对路径失效，出现 `config/install-sh: No such file or directory` 和 Error 127。

`package/e2fsprogs/e2fsprogs.mk` 在目标端和主机端的 configure 环境中都指定
`MKDIR_P="mkdir -p"`。Buildroot 自身也依赖这个命令，子目录可直接通过 PATH 查找。
目标端覆盖开发库和根文件系统安装，主机端提供创建 SD 根文件系统用的 mkfs.ext4。

新构建正常运行 `make -j16`。如果已经生成了含旧值的 Makefile，
只对受影响的包执行相应的重配置，再继续构建。

```sh
make -j16 e2fsprogs-reconfigure
make -j16 host-e2fsprogs-reconfigure
make -j16
```

本机先在 lib/et 复现了旧值的错误，随后检查两个包的 lib/et/Makefile 均为
`MKDIR_P = mkdir -p`，并验证 staging、target、host 的安装及完整镜像构建。
