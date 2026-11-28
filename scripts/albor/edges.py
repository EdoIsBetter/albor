#!/usr/bin/env python3
"""Report colour edges along a line of a 2x window snapshot, in points.

    edges.py IMAGE row Y [X0 X1]     scan left→right along y = Y pt
    edges.py IMAGE col X [Y0 Y1]     scan top→bottom along x = X pt

Prints each edge as `pt  rgb-before → rgb-after`. An edge is a jump of more than
THRESH in any channel between neighbouring pixels. Pure stdlib (zlib PNG decode).
"""
import struct, sys, zlib

import os
THRESH = int(os.environ.get("THRESH", "10"))


def load_png(path):
    data = open(path, 'rb').read()
    assert data[:8] == b'\x89PNG\r\n\x1a\n'
    pos, idat, w = 8, b'', None
    while pos < len(data):
        n, kind = struct.unpack('>I4s', data[pos:pos + 8])
        body = data[pos + 8:pos + 8 + n]
        if kind == b'IHDR':
            w, h, depth, ctype = struct.unpack('>IIBB', body[:10])
            assert depth == 8 and ctype in (2, 6), (depth, ctype)
            bpp = 4 if ctype == 6 else 3
        elif kind == b'IDAT':
            idat += body
        pos += 12 + n
    raw = zlib.decompress(idat)
    stride = w * bpp
    rows, prev = [], bytearray(stride)
    i = 0
    for _ in range(h):
        f = raw[i]; line = bytearray(raw[i + 1:i + 1 + stride]); i += 1 + stride
        for x in range(stride):
            a = line[x - bpp] if x >= bpp else 0
            b = prev[x]
            c = prev[x - bpp] if x >= bpp else 0
            if f == 1: line[x] = (line[x] + a) & 255
            elif f == 2: line[x] = (line[x] + b) & 255
            elif f == 3: line[x] = (line[x] + (a + b) // 2) & 255
            elif f == 4:
                p = a + b - c; pa, pb, pc = abs(p - a), abs(p - b), abs(p - c)
                line[x] = (line[x] + (a if pa <= pb and pa <= pc else b if pb <= pc else c)) & 255
        rows.append(line); prev = line
    return w, h, bpp, rows


def main():
    path, mode, at = sys.argv[1], sys.argv[2], float(sys.argv[3])
    w, h, bpp, rows = load_png(path)
    scale = 2
    px = lambda line, x: tuple(line[x * bpp:x * bpp + 3])
    if mode == 'row':
        y = int(at * scale); lo = int(float(sys.argv[4]) * scale) if len(sys.argv) > 4 else 0
        hi = int(float(sys.argv[5]) * scale) if len(sys.argv) > 5 else w
        pts = [px(rows[y], x) for x in range(lo, hi)]
    else:
        x = int(at * scale); lo = int(float(sys.argv[4]) * scale) if len(sys.argv) > 4 else 0
        hi = int(float(sys.argv[5]) * scale) if len(sys.argv) > 5 else h
        pts = [px(rows[y], x) for y in range(lo, hi)]
    for i in range(1, len(pts)):
        if max(abs(a - b) for a, b in zip(pts[i - 1], pts[i])) > THRESH:
            print(f"{(lo + i) / scale:7.1f}  {pts[i - 1]} -> {pts[i]}")


if __name__ == '__main__':
    main()
