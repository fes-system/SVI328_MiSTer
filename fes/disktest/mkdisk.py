#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-or-later
"""Build the bootable SV-801 test disk: mkdisk.py OUT.dsk (needs pasmo).

The image is the raw single-sided format the core takes: track 0 is 18 x 128
bytes, tracks 1-39 are 17 x 256 bytes, 172032 bytes in all.
"""
import pathlib
import subprocess
import sys
import tempfile

HERE = pathlib.Path(__file__).resolve().parent
BOOT, PROG = 0xC100, 0x9000
GLYPHS = """
- 00000 00000 00000 11111 00000 00000 00000
0 01110 10001 10011 10101 11001 10001 01110
1 00100 01100 00100 00100 00100 00100 01110
2 01110 10001 00001 00110 01000 10000 11111
3 11111 00010 00100 00010 00001 10001 01110
4 00010 00110 01010 10010 11111 00010 00010
5 11111 10000 11110 00001 00001 10001 01110
6 00110 01000 10000 11110 10001 10001 01110
7 11111 00001 00010 00100 01000 01000 01000
8 01110 10001 10001 01110 10001 10001 01110
9 01110 10001 10001 01111 00001 00010 01100
A 01110 10001 10001 11111 10001 10001 10001
B 11110 10001 10001 11110 10001 10001 11110
C 01110 10001 10000 10000 10000 10001 01110
D 11110 10001 10001 10001 10001 10001 11110
E 11111 10000 10000 11110 10000 10000 11111
F 11111 10000 10000 11110 10000 10000 10000
I 01110 00100 00100 00100 00100 00100 01110
K 10001 10010 10100 11000 10100 10010 10001
L 10000 10000 10000 10000 10000 10000 11111
M 10001 11011 10101 10101 10001 10001 10001
N 10001 11001 10101 10011 10001 10001 10001
O 01110 10001 10001 10001 10001 10001 01110
P 11110 10001 10001 11110 10000 10000 10000
R 11110 10001 10001 11110 10100 10010 10001
S 01111 10000 10000 01110 00001 00001 11110
T 11111 00100 00100 00100 00100 00100 00100
U 10001 10001 10001 10001 10001 10001 01110
V 10001 10001 10001 10001 10001 01010 00100
W 10001 10001 10001 10101 10101 11011 10001
Y 10001 10001 01010 00100 00100 00100 00100
"""


def font() -> bytes:
    """Characters 20h-5Fh; the ones the screen doesn't use stay blank."""
    out = bytearray(0x40 * 8)
    for line in GLYPHS.strip().splitlines():
        char, *rows = line.split()
        at = (ord(char) - 0x20) * 8
        out[at : at + 7] = bytes(int(row, 2) << 3 for row in rows)
    return bytes(out)


def sector(track: int, number: int, run: int) -> bytes:
    out = bytearray((ord("S"), ord("V"), track, number, run))
    x = (track * 8 + number + run) & 0xFF
    while len(out) < 256:
        x = (x * 5 + 1) & 0xFF
        out.append(x)
    return bytes(out)


def main() -> None:
    if len(sys.argv) != 2:
        sys.exit(__doc__)
    with tempfile.TemporaryDirectory() as tmp:
        work = pathlib.Path(tmp)
        (work / "font.bin").write_bytes(font())
        source = (HERE / "disktest.asm").read_text()
        # pasmo writes one contiguous file, so assemble the two parts apart
        head, rest = source.split("        org 0C100h\n")
        boot, prog = rest.split("        org PROG\n")
        parts = []
        for origin, body in (("0C100h", boot), ("PROG", prog)):
            (work / "part.asm").write_text(f"{head}        org {origin}\n{body}")
            subprocess.run(["pasmo", "part.asm", "part.bin"], cwd=work, check=True)
            parts.append((work / "part.bin").read_bytes())
    boot, prog = parts
    if len(boot) != 128 or len(prog) > 17 * 128:
        sys.exit(f"boot sector is {len(boot)} bytes, program {len(prog)}")
    image = boot + prog.ljust(17 * 128, b"\0")
    image += b"".join(sector(t, s, 0) for t in range(1, 40) for s in range(1, 18))
    assert len(image) == 172032
    pathlib.Path(sys.argv[1]).write_bytes(image)
    print(f"{sys.argv[1]}: program {len(prog)} of {17 * 128} bytes")


main()
