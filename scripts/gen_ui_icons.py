#!/usr/bin/env python3
"""生成 UI 小图标（菜单三横线 / 刷新环形箭头 / 全屏四角箭头），统一 22×18 白底透明。
用 4x 超采样抗锯齿，内容垂直居中，配合 Button icon 与 18px 文本水平对齐。"""
from PIL import Image, ImageDraw
import math, os

S = 4  # 超采样
COLOR = (255, 255, 255, 255)
OUT = "/Users/wanglu/Magic_Machines/assets/ui"


def save(name, w, h, fn):
    img = Image.new("RGBA", (w * S, h * S), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    fn(d, w * S, h * S)
    img = img.resize((w, h), Image.LANCZOS)
    img.save(os.path.join(OUT, name))
    print(f"OK {name} {w}x{h}")


# 菜单：三条横线，垂直居中，圆角端点
def menu(d, W, H):
    lw = max(2, int(2 * S))
    for cy in (0.27, 0.5, 0.73):
        y = int(cy * H)
        d.rounded_rectangle([int(0.12 * W), y - lw // 2, int(0.88 * W), y + lw // 2],
                            radius=lw // 2, fill=COLOR)


# 刷新：约 300° 圆弧 + 末端清晰箭头，缺口在右上
def refresh(d, W, H):
    cx, cy = W / 2, H / 2
    r = min(W, H) * 0.30
    lw = max(2, int(2.2 * S))
    # 圆弧：从 40° 到 320°（数学坐标，y 向上），缺口在右上
    pts = []
    for a in range(40, 321):
        rad = math.radians(a)
        pts.append((cx + r * math.cos(rad), cy - r * math.sin(rad)))
    d.line(pts, fill=COLOR, width=lw, joint="curve")
    # 箭头：在 320° 端点，三角形指向顺时针（沿圆弧 a 增大方向）
    a = 320
    rad = math.radians(a)
    tip = (cx + r * math.cos(rad), cy - r * math.sin(rad))
    # 切线方向（顺时针）＝ 圆弧上 a 增大方向
    t0 = (cx + r * math.cos(math.radians(a - 4)), cy - r * math.sin(math.radians(a - 4)))
    t1 = (cx + r * math.cos(math.radians(a + 4)), cy - r * math.sin(math.radians(a + 4)))
    dx, dy = t1[0] - t0[0], t1[1] - t0[1]
    L = math.hypot(dx, dy)
    if L > 0:
        dx, dy = dx / L, dy / L
    nx, ny = -dy, dx   # 法向（朝外）
    s = 8 * S
    w = 5 * S
    p2 = (tip[0] + dx * s - nx * w, tip[1] + dy * s - ny * w)
    p3 = (tip[0] + dx * s + nx * w, tip[1] + dy * s + ny * w)
    d.polygon([tip, p2, p3], fill=COLOR)


# 全屏：四角向外 L 形角括号
def fullscreen(d, W, H):
    lw = max(2, int(2 * S))
    m = int(3 * S)
    l = int(7 * S)
    # 左上角 ⌜（开口右下）
    d.line([(m, m), (m + l, m)], fill=COLOR, width=lw)
    d.line([(m, m), (m, m + l)], fill=COLOR, width=lw)
    # 右上角 ⌝（开口左下）
    d.line([(W - m - l, m), (W - m, m)], fill=COLOR, width=lw)
    d.line([(W - m, m), (W - m, m + l)], fill=COLOR, width=lw)
    # 左下角 ⌞（开口右上）
    d.line([(m, H - m - l), (m, H - m)], fill=COLOR, width=lw)
    d.line([(m, H - m), (m + l, H - m)], fill=COLOR, width=lw)
    # 右下角 ⌟（开口左上）
    d.line([(W - m - l, H - m), (W - m, H - m)], fill=COLOR, width=lw)
    d.line([(W - m, H - m - l), (W - m, H - m)], fill=COLOR, width=lw)


save("icon_menu.png", 22, 18, menu)
save("icon_refresh.png", 22, 18, refresh)
save("icon_fullscreen.png", 22, 18, fullscreen)
print("done")
