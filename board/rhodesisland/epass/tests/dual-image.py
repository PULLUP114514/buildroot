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
assert b"fdt-screen-laowu_dual" in (images / "dtbs.itb").read_bytes()
assert (images / "dt/screen/laowu_dual.dtbo").read_bytes() in (images / "dtbs.itb").read_bytes()
with TemporaryDirectory() as tmp:
    fat = Path(tmp) / "boot.fat"
    for variant in ("dma", "dual"):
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
                assert f"screen=laowu_{variant}".encode() in data.splitlines()
        print(image, "OK")

for name in ("etc/init.d/S01app", "etc/init.d/S16tvbasic", "usr/sbin/lcd-ddma",
             "etc/init.d/S15battery_hwcd", "usr/sbin/battery_hwcd",
             "root/app_360", "usr/bin/tv-basic"):
    data = check_output(["unsquashfs", "-cat", images / "rootfs.squashfs", name])
    assert data == (Path("output/target") / name).read_bytes(), name
print("LCD and TV startup scripts and executables match the target")
