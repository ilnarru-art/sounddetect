#!/usr/bin/env python3
"""Иконка 1024x1024: звуковая волна. Тёплая слева (человек), холодная справа (нейросеть).
Без сторонних библиотек."""
import json
import math
import os
import struct
import sys
import zlib

N = 1024
C = N / 2.0
ROOT = sys.argv[1] if len(sys.argv) > 1 else "."
OUT_DIR = os.path.join(ROOT, "songcheck", "Assets.xcassets", "AppIcon.appiconset")

HEIGHTS = [110, 175, 265, 205, 335, 440, 305, 530, 385, 295, 445, 255, 195, 150, 100]
COUNT = len(HEIGHTS)
SPACING = 56.0
BAR_R = 18.0
X0 = C - SPACING * (COUNT - 1) / 2.0

STOPS = [
    (0.00, (255, 150, 60)),
    (0.35, (255, 70, 150)),
    (0.68, (150, 90, 255)),
    (1.00, (40, 220, 255)),
]


def mix(a, b, t):
    return a + (b - a) * t


def grad(t):
    t = 0.0 if t < 0 else (1.0 if t > 1 else t)
    for k in range(len(STOPS) - 1):
        t0, c0 = STOPS[k]
        t1, c1 = STOPS[k + 1]
        if t <= t1:
            u = (t - t0) / (t1 - t0)
            return [mix(c0[i], c1[i], u) for i in range(3)]
    return list(STOPS[-1][1])


def cover(d):
    v = 0.5 - d
    if v < 0.0:
        return 0.0
    if v > 1.0:
        return 1.0
    return v


def seg_dist(px, py, ax, ay, bx, by):
    abx, aby = bx - ax, by - ay
    denom = abx * abx + aby * aby
    if denom == 0:
        return math.hypot(px - ax, py - ay)
    t = ((px - ax) * abx + (py - ay) * aby) / denom
    t = 0.0 if t < 0.0 else (1.0 if t > 1.0 else t)
    return math.hypot(px - (ax + abx * t), py - (ay + aby * t))


def blend(base, color, a):
    return [base[k] + (color[k] - base[k]) * a for k in range(3)]


def pixel(x, y):
    px, py = x + 0.5, y + 0.5
    dx, dy = px - C, py - C
    r = math.hypot(dx, dy)

    t = (px + py) / (2.0 * N)
    base = [mix(9, 28, t), mix(8, 14, t), mix(26, 70, t)]

    # Мягкое цветное свечение вдоль волны
    gc = grad(px / N)
    gl = 0.20 * math.exp(-(((dy / 250.0) ** 2) + ((dx / 540.0) ** 2)))
    base = [base[k] + gc[k] * gl for k in range(3)]

    # Ближайшие столбики волны
    f = (px - X0) / SPACING
    i0 = int(math.floor(f))
    best_d = 1e9
    best_i = 0
    for j in (i0, i0 + 1):
        if j < 0 or j >= COUNT:
            continue
        bx = X0 + j * SPACING
        half = max(HEIGHTS[j] / 2.0 - BAR_R, 0.0)
        d = seg_dist(px, py, bx, C - half, bx, C + half) - BAR_R
        if d < best_d:
            best_d = d
            best_i = j

    if best_d < 70:
        col = grad(best_i / (COUNT - 1))
        glow = 0.45 * math.exp(-((max(best_d, 0.0) / 26.0) ** 2))
        base = [base[k] + col[k] * glow for k in range(3)]
        cov = cover(best_d)
        if cov > 0:
            shade = 1.0 + 0.22 * (1.0 - min(1.0, abs(dy) / (HEIGHTS[best_i] / 2.0 + 1.0)))
            bar = [min(255.0, col[k] * shade) for k in range(3)]
            base = blend(base, bar, cov)

    vignette = 1.0 - 0.30 * ((r / 724.0) ** 2)
    return (
        int(min(255, max(0, base[0] * vignette + 0.5))),
        int(min(255, max(0, base[1] * vignette + 0.5))),
        int(min(255, max(0, base[2] * vignette + 0.5))),
    )


def write_png(path, rows):
    def chunk(tag, data):
        body = tag + data
        return struct.pack(">I", len(data)) + body + struct.pack(">I", zlib.crc32(body) & 0xFFFFFFFF)

    raw = b"".join(rows)
    png = b"\x89PNG\r\n\x1a\n"
    png += chunk(b"IHDR", struct.pack(">IIBBBBB", N, N, 8, 2, 0, 0, 0))
    png += chunk(b"IDAT", zlib.compress(raw, 9))
    png += chunk(b"IEND", b"")
    with open(path, "wb") as f:
        f.write(png)


def main():
    os.makedirs(OUT_DIR, exist_ok=True)
    rows = []
    for y in range(N):
        line = bytearray(1 + N * 3)
        i = 1
        for x in range(N):
            r, g, b = pixel(x, y)
            line[i] = r
            line[i + 1] = g
            line[i + 2] = b
            i += 3
        rows.append(bytes(line))
    write_png(os.path.join(OUT_DIR, "icon.png"), rows)

    with open(os.path.join(OUT_DIR, "Contents.json"), "w") as f:
        json.dump(
            {
                "images": [
                    {"filename": "icon.png", "idiom": "universal", "platform": "ios", "size": "1024x1024"}
                ],
                "info": {"author": "xcode", "version": 1},
            },
            f,
            indent=2,
        )
    with open(os.path.join(ROOT, "songcheck", "Assets.xcassets", "Contents.json"), "w") as f:
        json.dump({"info": {"author": "xcode", "version": 1}}, f, indent=2)
    print("Icon written to", OUT_DIR)


if __name__ == "__main__":
    main()
