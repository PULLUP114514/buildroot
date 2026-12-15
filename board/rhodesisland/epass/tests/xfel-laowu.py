#!/usr/bin/env python3
"""Exercise both LCD panels and boot media without starting xfel or accessing USB."""
import contextlib
import hashlib
import importlib.util
import io
from pathlib import Path
import struct
import subprocess
import sys
from tempfile import TemporaryDirectory
from unittest.mock import patch

sys.dont_write_bytecode = True
script = Path(__file__).resolve().parents[1] / "scripts/xfel-laowu.py"
spec = importlib.util.spec_from_file_location("launcher", script)
tool = importlib.util.module_from_spec(spec)
spec.loader.exec_module(tool)


def WriteManifest(root):
    (root / "SHA256SUMS").write_text("".join(
        f"{hashlib.sha256(p.read_bytes()).hexdigest()}  images/{p.name}\n"
        for p in sorted((root / "images").iterdir())))


def Check(root, medium, enable, flash, failure=None, screen=None, lcd_only=False):
    args = [str(script), medium, "0.5", "--archive", str(root)]
    if screen:
        args.extend(["--screen", screen])
    if enable:
        args.append("--writeback")
    if lcd_only:
        args.append("--lcd-only")
    if flash:
        args.append("--flash")

    memory = {}
    transfers = []
    commands = []

    def Run(cmd, **kwargs):
        commands.append(cmd)
        if cmd == ["xfel", "version"]:
            return subprocess.CompletedProcess(cmd, 0, "F1C200S")
        if cmd == ["dfu-util", "-l"]:
            return subprocess.CompletedProcess(cmd, 0, "Found DFU: [1f3a:1010]")
        if cmd[:2] == ["xfel", "write"]:
            memory[cmd[2]] = Path(cmd[3]).read_bytes()
        elif cmd[:2] == ["xfel", "read"]:
            data = memory[cmd[2]]
            assert int(cmd[3], 16) == len(data)
            Path(cmd[4]).write_bytes(b"wrong" if failure == "DRAM" else data)
        elif cmd[0] == "dfu-util" and "-D" in cmd:
            transfers.append((cmd[4], Path(cmd[6]).name))
        else:
            assert cmd in (["xfel", "ddr"], ["xfel", "exec", "0x81700000"],
                           ["dfu-util", "-d", "1f3a:1010", "-a", "rootfs", "-e"])
        return subprocess.CompletedProcess(cmd, 0)

    with patch.object(sys, "argv", args), patch.object(subprocess, "run", Run), \
            patch.object(subprocess, "Popen", side_effect=AssertionError("real process")), \
            patch.object(tool.shutil, "which", return_value="mock"), \
            patch.object(tool.time, "sleep"), contextlib.redirect_stdout(io.StringIO()) as output:
        try:
            tool.Main()
        except SystemExit as exc:
            if isinstance(failure, int):
                assert exc.code == failure, exc
            else:
                assert failure and failure in str(exc), exc
            assert not transfers
            if failure == "DRAM":
                assert not any(cmd[:2] == ["xfel", "exec"] for cmd in commands)
            else:
                assert not commands
            return
    assert not failure
    overlay = "hsd_dual" if screen == "hsd" else "laowu_dual"
    mode = "lcd_only=1" if lcd_only else f"writeback={int(enable)}"
    assert output.getvalue().splitlines()[0] == (
        f"target={medium} device_rev=0.5 screen={overlay} {mode} flags=0")
    if not flash:
        assert not commands
        return

    raw = memory["0x80000000"]
    env = f"device_rev=0.5\nscreen={overlay}\n".encode()
    if enable:
        env += b"extracmd=sun4i_tcon.writeback=1\n"
    if lcd_only:
        env += b"extracmd=sun4i_tcon.lcd_only=1\n"
    assert raw[16:] == env + b"\0"
    assert struct.unpack("<8sBBHI", raw[:16]) == (
        b"Mostima_", 1 if medium == "nand" else 2, 0, 0, len(env) + 1)
    assert transfers == list(zip(("uboot", "boot", "rootfs"), tool.FILES[medium]))
    assert commands[-1][-1] == "-e"


with TemporaryDirectory() as tmp:
    root = Path(tmp)
    images = root / "images"
    images.mkdir()
    for name in ("u-boot.bin", *tool.FILES["sd"], *tool.FILES["nand"]):
        (images / name).write_bytes(name.encode())
    writeback = b"extracmd=sun4i_tcon.writeback=1\n"
    laowu = b"device_rev=0.6\nscreen=laowu_dual\n"
    hsd = b"device_rev=0.6\nscreen=hsd_dual\n"
    profile = images / "env-laowu-wb.txt"
    profile.write_bytes(laowu + writeback)
    WriteManifest(root)
    # Old Laowu archives must remain usable but cannot supply HSD firmware.
    for medium in ("nand", "sd"):
        for enable in (False, True):
            Check(root, medium, enable, False)
            Check(root, medium, enable, True)
            Check(root, medium, enable, True, "Missing", screen="hsd")
        Check(root, medium, True, True, "DRAM")
    Check(root, "nand", True, True, screen="laowu")
    profile.write_bytes(b"changed")
    Check(root, "nand", True, True, "SHA-256")
    profile.unlink()
    Check(root, "sd", True, True, "Missing")
    Check(root, "sd", False, True)

    for enable, variant in ((False, "dual"), (True, "wb")):
        profile = images / f"env-hsd-{variant}.txt"
        expected = hsd + (writeback if enable else b"")
        profile.write_bytes(expected)
        WriteManifest(root)
        for medium in ("nand", "sd"):
            Check(root, medium, enable, False, screen="hsd")
            Check(root, medium, enable, True, screen="hsd")
            Check(root, medium, enable, True, "DRAM", screen="hsd")
        profile.write_bytes(laowu + (writeback if enable else b""))
        Check(root, "nand", enable, True, "SHA-256", screen="hsd")
        WriteManifest(root)
        Check(root, "nand", enable, True, "Unexpected boot profile", screen="hsd")
        profile.write_bytes(hsd + (b"" if enable else writeback))
        WriteManifest(root)
        Check(root, "sd", enable, True, "Unexpected boot profile", screen="hsd")
        profile.write_bytes(expected.replace(b"0.6", b"0.5"))
        WriteManifest(root)
        Check(root, "sd", enable, True, "Unexpected boot profile", screen="hsd")
        profile.unlink()

    with contextlib.redirect_stderr(io.StringIO()) as error:
        Check(root, "nand", True, True, 2, lcd_only=True)
    assert "--lcd-only" in error.getvalue() and "--writeback" in error.getvalue()

    for screen, base in (("hsd", hsd), ("laowu", laowu)):
        profile = images / f"env-{screen}-lcd.txt"
        Check(root, "sd", False, True, "Missing", screen, lcd_only=True)
        profile.write_bytes(base + b"extracmd=sun4i_tcon.lcd_only=1\n")
        WriteManifest(root)
        for medium in ("nand", "sd"):
            Check(root, medium, False, False, screen=screen, lcd_only=True)
            Check(root, medium, False, True, screen=screen, lcd_only=True)
            Check(root, medium, False, True, "DRAM", screen, lcd_only=True)
        profile.write_bytes(base + writeback)
        Check(root, "nand", False, True, "SHA-256", screen, lcd_only=True)
        WriteManifest(root)
        Check(root, "sd", False, True, "Unexpected boot profile", screen, lcd_only=True)
print("xfel preview, mailbox, DFU selection and pre-write failures passed")
