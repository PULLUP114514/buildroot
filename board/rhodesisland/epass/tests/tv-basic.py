#!/usr/bin/env python3
"""Exercise the packaged ARM terminal or a supplied native executable."""
import subprocess
import sys

cmd = sys.argv[1:] or ["qemu-arm", "output/target/lib/libc.so", "--library-path",
                       "output/target/lib", "output/target/usr/bin/tv-basic"]


def Screen(keys):
    raw = subprocess.check_output(cmd + ["--text"], input=keys.encode(), timeout=5)
    cells = raw.decode().splitlines()
    assert len(cells) == 25 and all(len(line) == 40 for line in cells)
    return [line.rstrip() for line in cells]


assert "**** RhodeIsland ePass basic ****" in Screen("")[1]
assert "42" in Screen("20 PRINT A*6\r\n10 A=7\r\nRUN\r\n")
assert "Hello" in Screen('10 PRINT "Hello"\n20 GOTO 10\n20\nRUN\n')
assert "15" in Screen("?(4+1)*2\b3\n")
assert "?DIVISION BY ZERO ERROR" in Screen("?1/0\n")
assert "?OVERFLOW ERROR" in Screen("?2147483647+1\n")
assert "?UNDEFINED LINE ERROR IN 10" in Screen("10 GOTO 50\nRUN\n")
assert "?STEP LIMIT ERROR IN 10" in Screen("10 GOTO 10\nRUN\n")
assert "?OUT OF MEMORY ERROR" in Screen("".join(f"{i} REM\n" for i in range(129)))
assert "READY." in Screen(("A" * 95 + "\b" * 95 + "?1\n") * 60)
ppm = subprocess.check_output(cmd + ["--ppm"], input=b"", timeout=5)
header = b"P6\n720 576\n255\n"
assert ppm.startswith(header) and len(ppm) == len(header) + 720 * 576 * 3
print("BASIC and 720x576 rendering passed")
