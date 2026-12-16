#!/usr/bin/env python3
"""Generate the 1024x1024 SimpleMangaReader app icon as a PNG.

Uses only the Python standard library (no Pillow) so it also runs on a clean
macOS GitHub Actions runner.
"""
import math
import struct
import sys
import zlib

SIZE = 1024


def clamp(v, lo=0.0, hi=1.0):
    return lo if v < lo else hi if v > hi else v


def rounded_rect_alpha(x, y, rx, ry, rw, rh, r):
    """Anti-aliased coverage for a rounded rectangle (top-left coords)."""
    px = x + 0.5 - (rx + rw / 2.0)
    py = y + 0.5 - (ry + rh / 2.0)
    qx = abs(px) - (rw / 2.0 - r)
    qy = abs(py) - (rh / 2.0 - r)
    outside = math.hypot(max(qx, 0.0), max(qy, 0.0))
    inside = min(max(qx, qy), 0.0)
    d = outside + inside - r
    return clamp(0.5 - d)


def circle_alpha(x, y, cx, cy, r):
    d = math.hypot(x + 0.5 - cx, y + 0.5 - cy) - r
    return clamp(0.5 - d)


def blend(buf, x, y, color, alpha):
    if alpha <= 0.0:
        return
    i = (y * SIZE + x) * 4
    inv = 1.0 - alpha
    buf[i] = round(buf[i] * inv + color[0] * alpha)
    buf[i + 1] = round(buf[i + 1] * inv + color[1] * alpha)
    buf[i + 2] = round(buf[i + 2] * inv + color[2] * alpha)
    buf[i + 3] = 255


def lerp(a, b, t):
    return a + (b - a) * t


def lerp3(c1, c2, t):
    return (lerp(c1[0], c2[0], t), lerp(c1[1], c2[1], t), lerp(c1[2], c2[2], t))


def fill_rounded_rect(buf, rx, ry, rw, rh, r, color, alpha=1.0):
    if isinstance(color, tuple) and isinstance(color[0], tuple):
        c_top, c_bot = color
    else:
        c_top = c_bot = color
    x0 = max(0, int(math.floor(rx)) - 1)
    x1 = min(SIZE, int(math.ceil(rx + rw)) + 1)
    y0 = max(0, int(math.floor(ry)) - 1)
    y1 = min(SIZE, int(math.ceil(ry + rh)) + 1)
    for y in range(y0, y1):
        t = clamp((y + 0.5 - ry) / rh)
        row_color = lerp3(c_top, c_bot, t)
        for x in range(x0, x1):
            a = rounded_rect_alpha(x, y, rx, ry, rw, rh, r) * alpha
            blend(buf, x, y, row_color, a)


def fill_circle(buf, cx, cy, radius, color, alpha=1.0):
    x0 = max(0, int(math.floor(cx - radius)) - 1)
    x1 = min(SIZE, int(math.ceil(cx + radius)) + 1)
    y0 = max(0, int(math.floor(cy - radius)) - 1)
    y1 = min(SIZE, int(math.ceil(cy + radius)) + 1)
    for y in range(y0, y1):
        for x in range(x0, x1):
            a = circle_alpha(x, y, cx, cy, radius) * alpha
            blend(buf, x, y, color, a)


def write_png(path, buf):
    raw = bytearray()
    stride = SIZE * 4
    for y in range(SIZE):
        raw.append(0)  # filter type: None
        raw.extend(buf[y * stride:(y + 1) * stride])

    def chunk(tag, data):
        return (
            struct.pack(">I", len(data))
            + tag
            + data
            + struct.pack(">I", zlib.crc32(tag + data) & 0xFFFFFFFF)
        )

    ihdr = struct.pack(">IIBBBBB", SIZE, SIZE, 8, 6, 0, 0, 0)
    png = (
        b"\x89PNG\r\n\x1a\n"
        + chunk(b"IHDR", ihdr)
        + chunk(b"IDAT", zlib.compress(bytes(raw), 9))
        + chunk(b"IEND", b"")
    )
    with open(path, "wb") as f:
        f.write(png)


def build_icon():
    buf = bytearray(SIZE * SIZE * 4)
    # Background: vertical dark-teal gradient (top to bottom).
    top = (11, 42, 52)
    mid = (14, 58, 70)
    bot = (17, 79, 92)
    for y in range(SIZE):
        t = y / (SIZE - 1)
        if t < 0.62:
            c = lerp3(top, mid, t / 0.62)
        else:
            c = lerp3(mid, bot, (t - 0.62) / 0.38)
        for x in range(SIZE):
            blend(buf, x, y, c, 1.0)

    # Folder back panel.
    fill_rounded_rect(buf, 210, 300, 604, 480, 58, (45, 216, 195))
    # Page sticking out of the folder.
    fill_rounded_rect(buf, 298, 392, 450, 140, 16, (255, 255, 255))
    # Dark book spine in the middle.
    fill_rounded_rect(buf, 470, 392, 100, 146, 6, (24, 25, 30))
    fill_rounded_rect(buf, 497, 420, 46, 16, 4, (187, 196, 213))
    fill_rounded_rect(buf, 497, 458, 46, 16, 4, (187, 196, 213))
    # Folder front pocket with a soft vertical gradient.
    fill_rounded_rect(buf, 210, 462, 604, 325, 58, ((47, 218, 199), (40, 196, 177)))
    # Small mint dot on the pocket.
    fill_circle(buf, 720, 667, 30, (154, 242, 229))
    return buf


def main():
    out = sys.argv[1] if len(sys.argv) > 1 else "AppIcon-1024.png"
    buf = build_icon()
    write_png(out, buf)
    print("wrote", out)


if __name__ == "__main__":
    main()
