#!/usr/bin/env python3
"""Read-only checks for the HSD and Laowu image variants, run from Buildroot."""
from pathlib import Path
from subprocess import check_output, run
from tempfile import TemporaryDirectory

M = 1024 * 1024
images = Path("output/images")
normal = images / "sd_image.img"
assert normal.stat().st_size == 306 * M
panels = ("laowu", "hsd")
for boot in ("u-boot.bin", "u-boot-sunxi-with-spl.bin", "u-boot-sunxi-with-nand-spl.bin"):
    env = (images / boot).read_bytes().split(b"\0")
    splash = next(entry for entry in env if entry.startswith(b"splash="))
    for panel in panels:
        assert f'"{panel}_dual"'.encode() in splash.split(b"; then")[0], boot
    assert b'"laowu_dma"' in splash
with normal.open("rb") as sd:
    sd.seek(0x2000)
    spl = (images / "u-boot-sunxi-with-spl.bin").read_bytes()
    assert sd.read(len(spl)) == spl
linux = Path("output/build/linux-5.4.99")
vmlinux = (linux / "vmlinux").read_bytes()
for param in ("writeback", "lcd_only", "lcd_fallback"):
    assert f"sun4i_tcon.{param}\0".encode() in vmlinux, param
assert (linux / "arch/arm/boot/zImage").read_bytes() == (images / "zImage").read_bytes()
kernel = (images / "kernel.itb").read_bytes()
assert (images / "zImage").read_bytes() in kernel
assert (images / "boot.itb").read_bytes()[M:] == kernel
assert check_output(["mtype", "-i", images / "bootfs.vfat", "::kernel.itb"]) == kernel
fit = images / "dtbs.itb"
assert (images / "boot.itb").read_bytes().startswith(fit.read_bytes())
assert check_output(["mtype", "-i", images / "bootfs.vfat", "::dtbs.itb"]) == fit.read_bytes()
for panel in panels:
    data = check_output(["fdtget", "-t", "bx", fit, f"/images/fdt-screen-{panel}_dual", "data"])
    assert bytes(int(x, 16) for x in data.split()) == (images / f"dt/screen/{panel}_dual.dtbo").read_bytes()
with TemporaryDirectory() as tmp:
    fat = Path(tmp) / "boot.fat"
    normal_env = b"device_rev=0.6\nscreen=hsd\n"
    assert check_output(["mtype", "-i", f"{normal}@@{M}", "::env.txt"]) == normal_env
    profiles = {("laowu", "dma"): b"device_rev=0.6\nscreen=laowu_dma\n"}
    for panel in panels:
        dual = f"device_rev=0.6\nscreen={panel}_dual\n".encode()
        profiles[panel, "dual"] = dual
        profiles[panel, "wb"] = dual + b"extracmd=sun4i_tcon.writeback=1\n"
        profiles[panel, "lcd"] = dual + b"extracmd=sun4i_tcon.lcd_only=1\n"
    for (panel, variant), expected_env in profiles.items():
        image = images / f"sd_{panel}_{variant}.img"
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
                name = name.replace(".txt", f"-{panel}-{variant}.txt")
            assert data == (images / name).read_bytes()
            if name.startswith("env-"):
                assert data == expected_env, (panel, variant, data)
            if name.startswith("README-"):
                assert f"screen={panel}".encode() in data
                if variant == "lcd":
                    assert b"sun4i_tcon.lcd_only=1" in data
        print(image, "OK")

for name in ("etc/init.d/S01app", "etc/init.d/S16tvbasic", "usr/sbin/lcd-ddma",
             "etc/init.d/S15battery_hwcd", "usr/sbin/battery_hwcd",
             "root/app_360", "usr/bin/tv-basic"):
    data = check_output(["unsquashfs", "-cat", images / "rootfs.squashfs", name])
    assert data == (Path("output/target") / name).read_bytes(), name
    if name == "usr/sbin/lcd-ddma":
        assert data == (Path(__file__).resolve().parents[1] / "rootfs" / name).read_bytes()
print("LCD and TV startup scripts and executables match the target")
