#!/usr/bin/env python3
"""生成六面骰的面贴图：浅灰底 + 中心大块圆点（六色，含白色圆点的深色描边）。
输出 assets/dice/face_0.png .. face_5.png（128x128，顺序 = UnitData.DieColor）。
颜色口径与 Narrator.FACE_COLORS 一致，保证骰子面与日志/卡面颜色统一。
"""
from PIL import Image, ImageDraw
import os

SIZE = 128
# 面颜色（0..5 白/黑/红/黄/蓝/绿）
COLORS = [
    (242, 244, 250),   # 白（充能）
    (77, 79, 92),      # 黑（万能）
    (230, 77, 71),     # 红
    (245, 204, 71),    # 黄
    (77, 148, 242),    # 蓝
    (92, 199, 117),    # 绿
]

OUT = os.path.join(os.path.dirname(__file__), "..", "assets", "dice")
os.makedirs(OUT, exist_ok=True)

for i, c in enumerate(COLORS):
    img = Image.new("RGB", (SIZE, SIZE), (232, 234, 240))   # 不透明浅灰底（骰子本色）
    d = ImageDraw.Draw(img)
    # 边缘深色棱线（相邻面分界）
    d.rectangle([0, 0, SIZE - 1, SIZE - 1], outline=(60, 62, 72), width=3)
    # 中心大圆点
    cx = cy = SIZE // 2
    r = SIZE * 0.34
    # 圆点外圈描边（让白/浅色圆点在浅灰底上也有轮廓）
    d.ellipse([cx - r - 3, cy - r - 3, cx + r + 3, cy + r + 3], fill=(40, 42, 52))
    # 圆点本体
    d.ellipse([cx - r, cy - r, cx + r, cy + r], fill=c)
    img.save(os.path.join(OUT, f"face_{i}.png"))
    print(f"face_{i}.png  {c}")
print("done ->", OUT)
