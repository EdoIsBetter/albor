#!/usr/bin/env python3
"""Crop a 2x window snapshot by a rect in points: crop.py IN OUT x y w h (pure stdlib)."""
import sys, struct, zlib, os
sys.path.insert(0, os.path.dirname(__file__))
from importlib.machinery import SourceFileLoader
edges = SourceFileLoader('edges', os.path.join(os.path.dirname(__file__), 'edges.py')).load_module()
src, out = sys.argv[1], sys.argv[2]
x, y, w, h = (int(float(v) * 2) for v in sys.argv[3:7])
W, H, bpp, rows = edges.load_png(src)
raw = b''.join(b'\0' + bytes(rows[r][x * bpp:(x + w) * bpp]) for r in range(y, min(y + h, H)))
def chunk(k, d): return struct.pack('>I', len(d)) + k + d + struct.pack('>I', zlib.crc32(k + d))
png = b'\x89PNG\r\n\x1a\n' + chunk(b'IHDR', struct.pack('>IIBBBBB', w, min(h, H - y), 8, 6 if bpp == 4 else 2, 0, 0, 0)) + chunk(b'IDAT', zlib.compress(raw)) + chunk(b'IEND', b'')
open(out, 'wb').write(png)
