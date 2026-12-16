#!/usr/bin/env python3
"""把即梦生成的水晶抠图后替换 assets/ui/crystal.png，并把光晕重生成紫金色（去冷青）。"""
import math
from pathlib import Path
import numpy as np
from PIL import Image

OUT = Path("assets/ui")

# 1) 水晶：抠图结果缩放到 384x512（3:4，与即梦原图同比例）
img = Image.open('/tmp/crystal_cutout.png')
img = img.resize((384, 512), Image.LANCZOS)
img.save(OUT / "crystal.png")
print("wrote crystal.png", img.size)

# 2) 光晕：紫金径向光晕（紫 #b48ae8 -> 金 #e6c476 -> 透明），去冷青蓝
size = 520
s = size
yy, xx = np.mgrid[0:s, 0:s].astype(np.float32) + 0.5
c = s / 2.0
dist = np.hypot(xx - c, yy - c)
r_corner = c * math.sqrt(2.0)
t = np.clip(dist / r_corner, 0.0, 1.0)

stops = [
    (0.00, (180 / 255.0, 138 / 255.0, 232 / 255.0, 0.32)),  # 紫 #b48ae8
    (0.45, (230 / 255.0, 196 / 255.0, 118 / 255.0, 0.12)),  # 金 #e6c476
    (0.70, (0.0, 0.0, 0.0, 0.0)),
    (1.00, (0.0, 0.0, 0.0, 0.0)),
]
pre = np.array([[r * a, g * a, b * a, a] for _, (r, g, b, a) in stops], dtype=np.float32)
pos = np.array([p for p, _ in stops], dtype=np.float32)
out = np.zeros((s, s, 4), dtype=np.float32)
for i in range(len(stops) - 1):
    p0, p1 = pos[i], pos[i + 1]
    k = np.clip((t - p0) / max(p1 - p0, 1e-6), 0.0, 1.0)
    seg = pre[i][None, None, :] * (1 - k[..., None]) + pre[i + 1][None, None, :] * k[..., None]
    m = (t >= p0) & (t <= p1 if i == len(stops) - 2 else t < p1)
    out = np.where(m[..., None], seg, out)
a = out[..., 3:4]
rgb = np.where(a > 1e-6, out[..., :3] / np.maximum(a, 1e-6), 0.0)
halo = Image.fromarray((np.concatenate([rgb, a], -1) * 255.0 + 0.5).astype(np.uint8), "RGBA")
halo.save(OUT / "crystal_halo.png")
print("wrote crystal_halo.png", halo.size)
