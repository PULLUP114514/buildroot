#!/usr/bin/env python3
"""Run the LCD mode checks and TV startup guard against temporary procfs and sysfs."""
from pathlib import Path
from subprocess import run
from tempfile import TemporaryDirectory

rootfs = Path(__file__).resolve().parents[1] / "rootfs"


def Check(command, expected=0):
    result = run(["sh", "-c", script, "lcd-ddma", command], capture_output=True, text=True)
    assert result.returncode == expected, (command, result)
    return result.stdout


def CheckSingle():
    Check("active", 1)
    Check("dual", 1)
    # The dummy TV executable is absent, so S16 must exit before checking it.
    run(["sh", "-c", startup, "S16tvbasic", "start"], check=True)


with TemporaryDirectory() as tmp:
    root = Path(tmp)
    script = (rootfs / "usr/sbin/lcd-ddma").read_text()
    script = script.replace("/proc/", f"{tmp}/proc/").replace("/sys/", f"{tmp}/sys/")
    helper = root / "lcd-ddma"
    helper.write_text(script)
    startup = (rootfs / "etc/init.d/S16tvbasic").read_text()
    startup = startup.replace("/usr/sbin/lcd-ddma", f"sh {helper}")
    startup = startup.replace("/usr/bin/tv-basic", f"{tmp}/tv-basic")

    tcon = root / "proc/device-tree/soc/lcd-controller@1c0c000"
    params = root / "sys/module/sun4i_tcon/parameters"
    fb = root / "sys/class/graphics/fb0"
    for path in (tcon, params, fb / "device"):
        path.mkdir(parents=True)
    (root / "proc/fb").write_text("0 LCD\n")
    (fb / "scanout").write_text("dclk=24000000\n")
    (fb / "device/defe_writeback").write_text("ready=1 frames=42\n")
    (tcon / "srgn,dual-display").touch()

    # Earlier kernels have no mode parameters.
    Check("dual")
    Check("active", 1)
    (params / "lcd_fallback").write_text("N\n")
    (params / "lcd_only").write_text("Y\n")
    CheckSingle()
    status = Check("status")
    assert "LCD-only DRM with DDMA" in status and "TV OUT is off" in status
    assert "0 LCD" in status and "red/blue swap disabled" in status
    assert status.count("dclk=24000000") == 5
    assert "defe_writeback ready=1 frames=42" in status

    for lcd in ("Y", "N"):
        (params / "lcd_only").write_text(lcd + "\n")
        (params / "lcd_fallback").write_text("Y\n")
        CheckSingle()
        status = Check("status")
        assert "DDMA stalled" in status and "defe_writeback" not in status

    (params / "lcd_fallback").write_text("N\n")
    (tcon / "srgn,swap-b-r").touch()
    (fb / "device/debe_capture").write_text("frames=1\n")
    Check("dual")
    Check("active", 1)
    status = Check("status")
    assert "red/blue swap enabled" in status and "debe_capture frames=1" in status

    (tcon / "srgn,dual-display").unlink()
    (params / "lcd_only").write_text("Y\n")
    CheckSingle()
    Check("status", 1)
    (tcon / "compatible").write_bytes(b"srgn,suniv-laowu-ddma\0")
    Check("active")
    Check("dual", 1)
print("LCD-only, fallback, dual, normal and color bar startup checks passed")
