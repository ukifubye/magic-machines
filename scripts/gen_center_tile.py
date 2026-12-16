#!/usr/bin/env python3
"""生成棋盘中心格的「魔法水晶」地面纹章：assets/ui/center_crystal.png (512×512, RGBA)。

设计约束（为什么长这样）：
- 贴图将铺在中心格平铺的 1.72×1.72 四边面上（Quad 水平放置），所以内容必须收在半径 0.74 世界单位
  以内（= 1024 画布半径 440px）——六边形棋格的内切圆半径约 0.814，超出就会溢出到邻格。
- 一色一义：只用晶石紫（#b48ae8 系），和标题晶石 / 中心格底色同一含义；不再引入新色。
- 外圈细环 + 刻度 + 环内小碎晶 = 「魔法阵 / 水晶纹章」的语汇；正中竖立六棱晶石（与标题晶石同形：
  尖顶尖底、左右竖直边）——桌游里「晶石」的母题在棋盘上延续。
- 1024 画布绘制 → LANCZOS 降到 512，边缘抗锯齿。
"""
from PIL import Image, ImageDraw, ImageFilter
import numpy as np
import math
import os

S = 1024
C = S // 2
OUT = os.path.join(os.path.dirname(__file__), "..", "assets", "ui", "center_crystal.png")

VIOLET = (180, 138, 232)       # #b48ae8
VIOLET_LIGHT = (226, 212, 255)
VIOLET_DEEP = (94, 70, 160)
WHITE = (255, 255, 255)


def radial_glow(size: int, radius: float, color, a_max: float) -> Image.Image:
    """中心亮 → 半径 radius 处透明的径向光晕。"""
    yy, xx = np.mgrid[0:size, 0:size]
    d = np.sqrt((xx - C) ** 2 + (yy - C) ** 2) / radius
    a = np.clip(1.0 - d, 0.0, 1.0) ** 2.2 * a_max
    a = np.clip(a, 0.0, 1.0)
    rgba = np.zeros((size, size, 4), dtype=np.uint8)
    rgba[..., 0], rgba[..., 1], rgba[..., 2] = color
    rgba[..., 3] = (a * 255).astype(np.uint8)
    return Image.fromarray(rgba, "RGBA")


img = Image.new("RGBA", (S, S), (0, 0, 0, 0))
img = Image.alpha_composite(img, radial_glow(S, 440, VIOLET, 0.30))   # 紫色柔光打底（中心格底色仍透出）

draw = ImageDraw.Draw(img, "RGBA")

# 外圈细环（主环）+ 内侧细环
r_out, r_in = 404, 372
draw.ellipse([C - r_out, C - r_out, C + r_out, C + r_out], outline=VIOLET + (215,), width=10)
draw.ellipse([C - r_in, C - r_in, C + r_in, C + r_in], outline=VIOLET_LIGHT + (120,), width=4)

# 12 道刻度（每 30°）：魔法阵的「齿」
for i in range(12):
    ang = math.radians(i * 30.0)
    r0, r1 = (414, 442) if i % 2 == 0 else (420, 438)
    w = 7 if i % 2 == 0 else 4
    p0 = (C + r0 * math.cos(ang), C + r0 * math.sin(ang))
    p1 = (C + r1 * math.cos(ang), C + r1 * math.sin(ang))
    draw.line([p0, p1], fill=VIOLET_LIGHT + (170,), width=w)

# 内侧虚弧（6 段，形成细密的一圈）
r_dash = 336
for i in range(6):
    a0 = i * 60.0 + 8.0
    a1 = i * 60.0 + 52.0
    draw.arc([C - r_dash, C - r_dash, C + r_dash, C + r_dash], a0, a1, fill=VIOLET + (120,), width=5)


def poly(pts, fill=None, outline=None, width=1):
    draw.polygon(pts, fill=fill)
    if outline:
        draw.line(pts + [pts[0]], fill=outline, width=width, joint="curve")


# ── 中央竖立六棱晶石（尖顶尖底、左右竖直边）
H, Wd = 330, 150
crystal = [(C, C - H), (C + Wd, C - H * 0.45), (C + Wd, C + H * 0.45), (C, C + H), (C - Wd, C + H * 0.45), (C - Wd, C - H * 0.45)]
# 晶石底影（贴地）
shade = Image.new("RGBA", (S, S), (0, 0, 0, 0))
sd = ImageDraw.Draw(shade)
sd.ellipse([C - 190, C + 250, C + 190, C + 350], fill=(20, 10, 45, 120))
shade = shade.filter(ImageFilter.GaussianBlur(26))
img.alpha_composite(shade)
draw = ImageDraw.Draw(img, "RGBA")

poly(crystal, fill=VIOLET + (225,))
# 左面提亮（受光面）/ 右面压暗（背光面）
left_facet = [(C, C - H), (C - Wd, C - H * 0.45), (C - Wd, C + H * 0.45), (C, C + H)]
right_facet = [(C, C - H), (C + Wd, C - H * 0.45), (C + Wd, C + H * 0.45), (C, C + H)]
draw.polygon(left_facet, fill=VIOLET_LIGHT + (95,))
draw.polygon(right_facet, fill=VIOLET_DEEP + (80,))
# 高光条（左上到中部）
draw.polygon([(C - 96, C - 132), (C - 46, C - 205), (C - 46, C + 70), (C - 96, C + 10)], fill=WHITE + (105,))
# 棱线
draw.line([(C, C - H), (C, C + H)], fill=WHITE + (170,), width=6)
draw.line([(C, C - H), (C - Wd, C - H * 0.45), (C - Wd, C + H * 0.45), (C, C + H)], fill=VIOLET_LIGHT + (235,), width=9, joint="curve")
draw.line([(C, C - H), (C + Wd, C - H * 0.45), (C + Wd, C + H * 0.45), (C, C + H)], fill=VIOLET_LIGHT + (235,), width=9, joint="curve")

# 环内两侧的小碎晶（漂浮感）
for sx, sy, hh, ww in [(-236, 60, 92, 38), (236, 60, 92, 38), (-262, -120, 56, 25), (262, -120, 56, 25)]:
    pts = [(C + sx, C + sy - hh), (C + sx + ww, C + sy), (C + sx, C + sy + hh), (C + sx - ww, C + sy)]
    draw.polygon(pts, fill=VIOLET + (185,))
    draw.line(pts + [pts[0]], fill=VIOLET_LIGHT + (220,), width=4, joint="curve")

# 四角小十字星（魔法闪光）
for sx, sy, rr in [(-300, -210, 26), (310, 140, 22), (150, -235, 16), (-190, 265, 15)]:
    draw.line([(C + sx - rr, C + sy), (C + sx + rr, C + sy)], fill=WHITE + (190,), width=5)
    draw.line([(C + sx, C + sy - rr), (C + sx, C + sy + rr)], fill=WHITE + (190,), width=5)
    draw.ellipse([C + sx - 7, C + sy - 7, C + sx + 7, C + sy + 7], fill=WHITE + (230,))

# 降采样 → 512，并把内容裁在半径 440px（防止任何像素贴到六边形边界外）
out = img.resize((512, 512), Image.LANCZOS)
arr = np.array(out).astype(np.float32)
yy, xx = np.mgrid[0:512, 0:512]
d = np.sqrt((xx - 255.5) ** 2 + (yy - 255.5) ** 2) / 220.0
fade = np.clip(1.0 - np.clip((d - 0.96) / 0.04, 0.0, 1.0), 0.0, 1.0)
arr[..., 3] *= fade
Image.fromarray(arr.astype(np.uint8), "RGBA").save(OUT)
print("wrote", os.path.abspath(OUT), out.size)
