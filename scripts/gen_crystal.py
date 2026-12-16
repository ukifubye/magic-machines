#!/usr/bin/env python3
"""按 sketches/002-soft-fusion/index.html 的 CSS 规范生成标题画面晶石两张贴图。

样稿（002-soft-fusion）原样：
  .gem     90x128, clip-path: polygon(50% 0, 100% 18%, 100% 82%, 50% 100%, 0 82%, 0 18%)
           background: linear-gradient(160deg, #9fd8e6 0%, #eaf6fa 45%, #f0d9a8 100%)
  .gem::after  linear-gradient(120deg, rgba(255,255,255,.6) 0%, transparent 42%, rgba(120,80,40,.1) 100%)
  .gem-halo   260x260 圆, radial-gradient(circle, rgba(170,190,230,.28) 0%, rgba(201,162,75,.1) 45%, transparent 70%)

输出：
  assets/ui/crystal.png       360x512（90:128 等比放大 4 倍）
  assets/ui/crystal_halo.png  520x520（260 放大 2 倍）
"""
import math
import sys
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw

OUT_DIR = Path(sys.argv[1] if len(sys.argv) > 1 else "assets/ui")


def hex_rgb(h: str):
    h = h.lstrip("#")
    return tuple(int(h[i:i + 2], 16) / 255.0 for i in (0, 2, 4))


def css_linear_gradient(w: int, h: int, angle_deg: float, stops):
    """CSS linear-gradient(angle, stops)，stops = [(pos, (r,g,b,a)), ...]（sRGB，pos 0..1）。

    返回未预乘的 HxWx4 float32 RGBA。插值在预乘 alpha 空间做（浏览器行为）。
    角度：0deg = to top，90deg = to right。
    """
    rad = math.radians(angle_deg)
    dx, dy = math.sin(rad), -math.cos(rad)          # 屏幕坐标 y 向下
    length = abs(w * dx) + abs(h * dy)               # 渐变线长度
    yy, xx = np.mgrid[0:h, 0:w].astype(np.float32) + 0.5
    # 相对盒子中心在渐变方向上的投影 → t ∈ [0,1]
    t = ((xx - w / 2.0) * dx + (yy - h / 2.0) * dy) / length + 0.5
    t = np.clip(t, 0.0, 1.0)

    out = np.zeros((h, w, 4), dtype=np.float32)
    # 预乘后的 stop 颜色
    pre = np.array([[r * a, g * a, b * a, a] for pos, (r, g, b, a) in stops], dtype=np.float32)
    pos = np.array([p for p, _ in stops], dtype=np.float32)

    for i in range(len(stops) - 1):
        p0, p1 = pos[i], pos[i + 1]
        c0, c1 = pre[i], pre[i + 1]
        k = np.clip((t - p0) / max(p1 - p0, 1e-6), 0.0, 1.0)
        seg = c0[None, None, :] * (1.0 - k[..., None]) + c1[None, None, :] * k[..., None]
        m = (t >= p0) & (t <= p1 if i == len(stops) - 2 else t < p1)
        out = np.where(m[..., None], seg, out)
    # 解预乘
    a = out[..., 3:4]
    rgb = np.where(a > 1e-6, out[..., :3] / np.maximum(a, 1e-6), 0.0)
    return np.concatenate([np.clip(rgb, 0, 1), np.clip(a, 0, 1)], axis=-1)


def over(dst: np.ndarray, src: np.ndarray) -> np.ndarray:
    """src over dst（未预乘 RGBA）。"""
    sa = src[..., 3:4]
    da = dst[..., 3:4]
    oa = sa + da * (1 - sa)
    rgb = np.where(oa > 1e-6, (src[..., :3] * sa + dst[..., :3] * da * (1 - sa)) / np.maximum(oa, 1e-6), 0.0)
    return np.concatenate([np.clip(rgb, 0, 1), np.clip(oa, 0, 1)], axis=-1)


def make_crystal(unit_w=90, unit_h=128, scale=4, supersample=4):
    ss = scale * supersample
    w, h = unit_w * ss, unit_h * ss

    base = css_linear_gradient(w, h, 160, [
        (0.0, (*hex_rgb("#9fd8e6"), 1.0)),
        (0.45, (*hex_rgb("#eaf6fa"), 1.0)),
        (1.0, (*hex_rgb("#f0d9a8"), 1.0)),
    ])
    sheen = css_linear_gradient(w, h, 120, [
        (0.0, (1.0, 1.0, 1.0, 0.6)),
        (0.42, (0.0, 0.0, 0.0, 0.0)),
        (1.0, (120 / 255.0, 80 / 255.0, 40 / 255.0, 0.1)),
    ])
    img = over(base, sheen)

    # 六边形竖直晶体：尖顶 / 尖底 / 两侧竖直平边
    pts = [(0.50, 0.00), (1.00, 0.18), (1.00, 0.82), (0.50, 1.00), (0.00, 0.82), (0.00, 0.18)]
    mask = Image.new("L", (w, h), 0)
    ImageDraw.Draw(mask).polygon([(x * w, y * h) for x, y in pts], fill=255)
    # 先在超采样尺寸加遮罩，再缩小
    rgba = Image.fromarray((img * 255.0 + 0.5).astype(np.uint8), "RGBA")
    rgba.putalpha(mask)
    return rgba.resize((unit_w * scale, unit_h * scale), Image.LANCZOS)


def make_halo(unit=260, scale=2, supersample=2):
    size = unit * scale * supersample
    yy, xx = np.mgrid[0:size, 0:size].astype(np.float32) + 0.5
    c = size / 2.0
    dist = np.hypot(xx - c, yy - c)
    r_corner = c * math.sqrt(2.0)          # farthest-corner 半径
    t = np.clip(dist / r_corner, 0.0, 1.0)

    stops = [
        (0.0, (170 / 255.0, 190 / 255.0, 230 / 255.0, 0.28)),
        (0.45, (201 / 255.0, 162 / 255.0, 75 / 255.0, 0.10)),
        (0.70, (0.0, 0.0, 0.0, 0.0)),
        (1.0, (0.0, 0.0, 0.0, 0.0)),
    ]
    pre = np.array([[r * a, g * a, b * a, a] for _, (r, g, b, a) in stops], dtype=np.float32)
    pos = np.array([p for p, _ in stops], dtype=np.float32)
    out = np.zeros((size, size, 4), dtype=np.float32)
    for i in range(len(stops) - 1):
        p0, p1 = pos[i], pos[i + 1]
        k = np.clip((t - p0) / max(p1 - p0, 1e-6), 0.0, 1.0)
        seg = pre[i][None, None, :] * (1 - k[..., None]) + pre[i + 1][None, None, :] * k[..., None]
        m = (t >= p0) & (t <= p1 if i == len(stops) - 2 else t < p1)
        out = np.where(m[..., None], seg, out)
    a = out[..., 3:4]
    rgb = np.where(a > 1e-6, out[..., :3] / np.maximum(a, 1e-6), 0.0)
    rgba = Image.fromarray((np.concatenate([rgb, a], -1) * 255.0 + 0.5).astype(np.uint8), "RGBA")
    return rgba.resize((unit * scale, unit * scale), Image.LANCZOS)


if __name__ == "__main__":
    OUT_DIR.mkdir(parents=True, exist_ok=True)
    crystal = make_crystal()
    crystal.save(OUT_DIR / "crystal.png")
    halo = make_halo()
    halo.save(OUT_DIR / "crystal_halo.png")
    print("wrote", OUT_DIR / "crystal.png", crystal.size)
    print("wrote", OUT_DIR / "crystal_halo.png", halo.size)
