#!/usr/bin/env python3
"""Seamless paper tile for the new tab page (brand brief: "paper on new tab much finer and
lighter: freq 1.6, emboss 1.2, alpha .45"). Tileable fractal value noise, lit from the top
left like feDiffuseLighting; light peaks white, valleys black, both on transparent.
    paper.py OUT.png [size]"""
import math, random, struct, sys, zlib

size = int(sys.argv[2]) if len(sys.argv) > 2 else 256
rnd = random.Random(23)

def lattice(n):
    return [[rnd.random() for _ in range(n)] for _ in range(n)]

def smooth(t): return t * t * (3 - 2 * t)

def value_noise(grid, n, x, y):          # periodic over n cells
    x0, y0 = int(math.floor(x)) % n, int(math.floor(y)) % n
    x1, y1 = (x0 + 1) % n, (y0 + 1) % n
    fx, fy = smooth(x - math.floor(x)), smooth(y - math.floor(y))
    a = grid[y0][x0] + (grid[y0][x1] - grid[y0][x0]) * fx
    b = grid[y1][x0] + (grid[y1][x1] - grid[y1][x0]) * fx
    return a + (b - a) * fy

octaves = [(size // 2, 1.0), (size, 0.7), (size // 4, 0.25)]   # cells per tile, weight: fine fibre only
grids = [(lattice(n), n, w) for n, w in octaves]
h = [[0.0] * size for _ in range(size)]
for y in range(size):
    for x in range(size):
        v = sum(w * value_noise(g, n, x * n / size, y * n / size) for g, n, w in grids)
        h[y][x] = v / sum(w for _, _, w in grids)

emboss, alpha = 1.2, 0.30
rows = []
for y in range(size):
    row = bytearray([0])
    for x in range(size):
        dx = h[y][(x + 1) % size] - h[y][(x - 1) % size]
        dy = h[(y + 1) % size][x] - h[(y - 1) % size][x]
        light = max(-1.0, min(1.0, (-dx - dy) * emboss * 6))       # lit from the top left
        a = int(min(1.0, abs(light)) * alpha * 255)
        c = 255 if light > 0 else 0
        row += bytes([c, c, c, a])
    rows.append(bytes(row))

def chunk(t, d): return struct.pack('>I', len(d)) + t + d + struct.pack('>I', zlib.crc32(t + d) & 0xffffffff)
png = b'\x89PNG\r\n\x1a\n' + chunk(b'IHDR', struct.pack('>IIBBBBB', size, size, 8, 6, 0, 0, 0)) \
    + chunk(b'IDAT', zlib.compress(b''.join(rows), 9)) + chunk(b'IEND', b'')
open(sys.argv[1], 'wb').write(png)
