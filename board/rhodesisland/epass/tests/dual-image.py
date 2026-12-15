#!/usr/bin/env python3
"""Read-only checks for the laowu SD image variants, run from Buildroot."""
from pathlib import Path
from subprocess import check_output, run
from tempfile import TemporaryDirectory

M = 1024 * 1024
images = Path("output/images")
normal = images / "sd_image.img"
assert normal.stat().st_size == 306 * M
assert b"laowu_dual" in (images / "u-boot-sunxi-with-spl.bin").read_bytes()
linux = Path("output/build/linux-5.4.99")
assert b"sun4i_tcon.writeback\0" in (linux / "vmlinux").read_bytes()
assert (linux / "arch/arm/boot/zImage").read_bytes() == (images / "zImage").read_bytes()
kernel = (images / "kernel.itb").read_bytes()
assert (images / "zImage").read_bytes() in kernel
assert (images / "boot.itb").read_bytes()[M:] == kernel
assert check_output(["mtype", "-i", images / "bootfs.vfat", "::kernel.itb"]) == kernel
assert b"fdt-screen-laowu_dual" in (images / "dtbs.itb").read_bytes()
assert (images / "dt/screen/laowu_dual.dtbo").read_bytes() in (images / "dtbs.itb").read_bytes()
with TemporaryDirectory() as tmp:
    fat = Path(tmp) / "boot.fat"
    normal_env = b"device_rev=0.6\nscreen=hsd\n"
    assert check_output(["mtype", "-i", f"{normal}@@{M}", "::env.txt"]) == normal_env
    dual_env = normal_env.replace(b"screen=hsd", b"screen=laowu_dual")
    profiles = {
        "dma": normal_env.replace(b"screen=hsd", b"screen=laowu_dma"),
        "dual": dual_env,
        "wb": dual_env + b"extracmd=sun4i_tcon.writeback=1\n",
    }
    for variant, expected_env in profiles.items():
        image = images / f"sd_laowu_{variant}.img"
        assert normal.stat().st_size == image.stat().st_size
        with normal.open("rb") as src, image.open("rb") as dst:
            assert src.read(M) == dst.read(M)
            fat.write_bytes(dst.read(8 * M))
            src.seek(9 * M)
            for _ in range(297):
                assert src.read(M) == dst.read(M)
        run(["fsck.fat", "-n", fat], check=True)
        for name in ("kernel.itb", "dtbs.itb", "env.txt", "README.txt"):
            data = check_output(["mtype", "-i", fat, "::" + name])
            if name.endswith(".txt"):
                name = name.replace(".txt", f"-laowu-{variant}.txt")
            assert data == (images / name).read_bytes()
            if name.startswith("env-"):
                assert data == expected_env, (variant, data)
        print(image, "OK")

for name in ("etc/init.d/S01app", "etc/init.d/S16tvbasic", "usr/sbin/lcd-ddma",
             "etc/init.d/S15battery_hwcd", "usr/sbin/battery_hwcd",
             "root/app_360", "usr/bin/tv-basic"):
    data = check_output(["unsquashfs", "-cat", images / "rootfs.squashfs", name])
    assert data == (Path("output/target") / name).read_bytes(), name
print("LCD and TV startup scripts and executables match the target")
