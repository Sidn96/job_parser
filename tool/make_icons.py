#!/usr/bin/env python3
"""Renders extension/icons/icon{16,32,48,128}.png (no dependencies).

A blue rounded square (the badge colour, #1565C0) with white radar rings,
a sweep line and a blip. Drawn with 4x4 supersampling for anti-aliasing.
Run from the repo root: python3 tool/make_icons.py
"""
import math
import struct
import zlib
from pathlib import Path

BLUE = (0x15, 0x65, 0xC0)
WHITE = (0xFF, 0xFF, 0xFF)
SS = 4  # supersamples per axis


def coverage(x, y):
    """Colour and alpha at (x, y) in a unit square."""
    # Rounded square background, corner radius 0.22.
    r = 0.22
    cx, cy = min(max(x, r), 1 - r), min(max(y, r), 1 - r)
    if (x - cx) ** 2 + (y - cy) ** 2 > r * r:
        return None
    dx, dy = x - 0.5, y - 0.5
    d = math.hypot(dx, dy)
    stroke = 0.055
    # Two rings.
    for ring in (0.17, 0.33):
        if abs(d - ring) < stroke / 2:
            return WHITE
    # Sweep line from centre towards the upper right.
    angle = math.radians(-45)
    ux, uy = math.cos(angle), math.sin(angle)
    t = dx * ux + dy * uy
    if 0 <= t <= 0.36 and abs(-dx * uy + dy * ux) < stroke / 2:
        return WHITE
    # Centre dot and a blip on the outer ring.
    if d < 0.055:
        return WHITE
    bx, by = 0.5 + 0.33 * math.cos(math.radians(200)), 0.5 + 0.33 * math.sin(math.radians(200))
    if math.hypot(x - bx, y - by) < 0.075:
        return WHITE
    return BLUE


def render(size):
    rows = []
    for py in range(size):
        row = bytearray([0])  # filter: none
        for px in range(size):
            acc = [0, 0, 0, 0]
            for sy in range(SS):
                for sx in range(SS):
                    c = coverage((px + (sx + 0.5) / SS) / size, (py + (sy + 0.5) / SS) / size)
                    if c is not None:
                        acc[0] += c[0]; acc[1] += c[1]; acc[2] += c[2]; acc[3] += 1
            n = acc[3]
            if n == 0:
                row += bytes(4)
            else:
                row += bytes([acc[0] // n, acc[1] // n, acc[2] // n, 255 * n // (SS * SS)])
        rows.append(bytes(row))
    return png(size, b"".join(rows))


def png(size, raw):
    def chunk(kind, data):
        return struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data) & 0xFFFFFFFF)
    header = struct.pack(">IIBBBBB", size, size, 8, 6, 0, 0, 0)  # 8-bit RGBA
    return b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", header) + chunk(b"IDAT", zlib.compress(raw, 9)) + chunk(b"IEND", b"")


if __name__ == "__main__":
    out = Path("extension/icons")
    out.mkdir(parents=True, exist_ok=True)
    for s in (16, 32, 48, 128):
        (out / f"icon{s}.png").write_bytes(render(s))
        print(f"icon{s}.png")
