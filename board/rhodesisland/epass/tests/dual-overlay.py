#!/usr/bin/env python3
"""Verify the actual dual overlays against each RGB base device tree."""
from pathlib import Path
from subprocess import check_output, run
from tempfile import TemporaryDirectory

images = Path("output/images")
trees = images / "dt"


def Read(tree, node, name, kind="s"):
    return check_output(["fdtget", "-t", kind, tree, node, name], text=True).strip()


def CheckPanel(tree, original, screen):
    def Node(label):
        return Read(tree, "/__symbols__", label)

    def Cells(label, name):
        return Read(tree, Node(label), name, "u")

    def Props(label):
        return check_output(["fdtget", "-p", tree, Node(label)], text=True).splitlines()

    for label in ("st7701initseq", "panel", "de", "fe0", "be0", "tcon0", "dma"):
        if "status" in Props(label):
            assert Read(tree, Node(label), "status") == "okay", label
    assert Read(tree, Node("tve0"), "status") == "disabled"
    assert Read(tree, Node("panel"), "compatible") == "lattland,mostima simple-panel"
    assert Cells("st7701initseq", "init-sequence") == Read(
        original, Node("st7701initseq"), "init-sequence", "u")
    vbp = 10 if screen == "hsd" else 9
    assert Cells("st7701initseq", "srgn,panel-timing") == f"24000 360 84 6 78 640 16 4 {vbp}"
    assert ("srgn,swap-b-r" in Props("tcon0")) == (screen == "laowu")
    for label in ("tcon0", "be0"):
        assert "srgn,dual-display" in Props(label)
    assert Cells("tcon0", "srgn,panel-init") == Cells("st7701initseq", "phandle")
    assert Cells("tcon0", "srgn,tv-encoder") == Cells("tve0", "phandle")
    assert Cells("tcon0", "dmas") == Cells("dma", "phandle") + " 1 2"
    assert Cells("tcon0", "assigned-clock-rates") == "216000000"
    if screen == "hsd":
        assert Cells("tcon0", "srgn,ddma-clock-div") == "14"
    else:
        assert "srgn,ddma-clock-div" not in Props("tcon0")
    assert "srgn,ddma-clock-div" not in check_output(
        ["fdtget", "-p", original, Node("tcon0")], text=True).splitlines()
    assert Read(tree, Node("tcon0"), "clock-names") == "ahb tcon-ch0 tcon-ch1 tv-bus tv-2x"


with TemporaryDirectory() as tmp:
    original = Path(tmp) / "single.dtb"
    dual = Path(tmp) / "dual.dtb"
    for rev in ("0.1", "0.2", "0.3", "0.5", "0.6"):
        base = trees / "base" / f"devicetree-{rev}.dtb"
        for screen in ("hsd", "laowu"):
            for name, path in ((screen, original), (screen + "_dual", dual)):
                overlay = trees / "screen" / f"{name}.dtbo"
                run(["fdtoverlay", "-i", base, "-o", path, overlay], check=True)
            CheckPanel(dual, original, screen)
        print(f"{rev} HSD and Laowu dual panel timing, wiring and DMA OK")
