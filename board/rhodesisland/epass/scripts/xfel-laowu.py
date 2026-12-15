#!/usr/bin/env python3
"""Flash archived ePass Laowu or HSD DDMA firmware using the Mostima_ FEL mailbox."""
import argparse
import hashlib
from pathlib import Path
import shlex
import shutil
import struct
import subprocess
import tempfile
import time

DFU = "1f3a:1010"
SCREENS = {"laowu": "laowu_dual", "hsd": "hsd_dual"}
FILES = {
    "nand": ("u-boot-sunxi-with-nand-spl.bin", "boot.itb", "rootfs_ubi.img"),
    "sd": ("u-boot-sunxi-with-spl.bin", "bootfs.vfat", "rootfs.ext4"),
}


def Environment(rev, variant, screen):
    env = f"device_rev={rev}\nscreen={SCREENS[screen]}\n".encode()
    if variant == "lcd":
        env += b"extracmd=sun4i_tcon.lcd_only=1\n"
    elif variant == "wb":
        env += b"extracmd=sun4i_tcon.writeback=1\n"
    return env


def Mailbox(medium, rev, variant, screen):
    env = Environment(rev, variant, screen) + b"\0"
    # Flags zero: no user data wipe and no forced NAND scrub.
    return struct.pack("<8sBB2xI", b"Mostima_", 1 if medium == "nand" else 2,
                       0, len(env)) + env


def VerifyArchive(root, names):
    manifest = {}
    for line in (root / "SHA256SUMS").read_text().splitlines():
        digest, name = line.split(None, 1)
        manifest[name] = digest
    for name in names:
        path = root / "images" / name
        if not path.is_file() or "images/" + name not in manifest:
            raise SystemExit(f"Missing archived file or checksum: {name}")
        if hashlib.sha256(path.read_bytes()).hexdigest() != manifest.get("images/" + name):
            raise SystemExit(f"SHA-256 mismatch: {name}")


def WaitDfu():
    end = time.monotonic() + 45
    while time.monotonic() < end:
        result = subprocess.run(["dfu-util", "-l"], capture_output=True, text=True, timeout=5)
        if f"found dfu: [{DFU}]" in result.stdout.lower():
            return
        time.sleep(0.5)
    raise SystemExit("DFU timed out, stopped before the next partition")


def Main():
    parser = argparse.ArgumentParser(description=__doc__, allow_abbrev=False)
    parser.add_argument("medium", choices=FILES)
    parser.add_argument("rev", choices=("0.1", "0.2", "0.3", "0.5", "0.6", "p0.1"))
    parser.add_argument("--screen", choices=SCREENS, default="laowu",
                        help="LCD panel (default: laowu)")
    parser.add_argument("--archive", type=Path, default=Path(__file__).resolve().parent)
    parser.set_defaults(variant="dual")
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--writeback", dest="variant", action="store_const", const="wb",
                      help="enable DEFE and DEBE experiments in dual-screen mode")
    mode.add_argument("--lcd-only", dest="variant", action="store_const", const="lcd",
                      help="use LCD DDMA with automatic DEFE writeback and no TV output")
    parser.add_argument("--flash", action="store_true", help="execute writes (default: preview only)")
    args = parser.parse_args()
    root = args.archive.resolve()
    images = root / "images"
    names = FILES[args.medium]
    # Legacy Laowu software dual-screen archives may lack an environment file.
    if args.screen == "hsd" or args.variant != "dual":
        profile = f"env-{args.screen}-{args.variant}.txt"
        VerifyArchive(root, (profile,))
        if (images / profile).read_bytes() != Environment("0.6", args.variant, args.screen):
            raise SystemExit(f"Unexpected boot profile in archive: {profile}")
    VerifyArchive(root, ("u-boot.bin", *names))
    info = Mailbox(args.medium, args.rev, args.variant, args.screen)
    mode_info = "lcd_only=1" if args.variant == "lcd" else f"writeback={int(args.variant == 'wb')}"
    print(f"target={args.medium} device_rev={args.rev} screen={SCREENS[args.screen]} "
          f"{mode_info} flags=0")
    if args.flash:
        if not all(shutil.which(tool) for tool in ("xfel", "dfu-util")):
            raise SystemExit("Install xfel and dfu-util first")
        version = subprocess.check_output(["xfel", "version"], text=True, timeout=10)
        if "F1C100S" not in version.upper() and "F1C200S" not in version.upper():
            raise SystemExit("Unexpected FEL device: " + version)
    else:
        print("PREVIEW ONLY. No USB operations.")

    def Run(*cmd):
        cmd = list(map(str, cmd))
        print(shlex.join(cmd), flush=True)
        if args.flash:
            subprocess.run(cmd, check=True, timeout=300)

    with tempfile.TemporaryDirectory() as temp:
        mailbox = Path(temp) / "bootinfo.bin"
        mailbox.write_bytes(info)
        Run("xfel", "ddr")
        for addr, path in (("0x80000000", mailbox), ("0x81700000", images / "u-boot.bin")):
            check = Path(temp) / (addr + ".bin")
            Run("xfel", "write", addr, path)
            Run("xfel", "read", addr, hex(path.stat().st_size), check)
            if args.flash and check.read_bytes() != path.read_bytes():
                raise SystemExit(f"DRAM readback failed at {addr}")
        Run("xfel", "exec", "0x81700000")
        for alt, name in zip(("uboot", "boot", "rootfs"), names):
            if args.flash:
                WaitDfu()
            Run("dfu-util", "-d", DFU, "-a", alt, "-D", images / name)
            if args.flash:
                time.sleep(2)
        Run("dfu-util", "-d", DFU, "-a", "rootfs", "-e")


if __name__ == "__main__":
    Main()
