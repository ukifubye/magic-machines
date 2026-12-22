#!/usr/bin/env python3
"""生成状态效果图标图集：assets/ui/status_icons.png（9 列 × 2 行，每格 96px，18 个图标）。

设计约束：
- 索引顺序必须与 scenes/main.gd 的 STATUS_ICON_INDEX 完全一致（按状态 key 字母序）。
- 纯图形（不用汉字），形状语义自明；颜色只区分「类别」四义，一色一义：
    琥珀 = 控制（眩晕/禁锢）      红 = 减益（攻击/移动/射程下降、流血、中毒、燃烧、冰缓）
    绿 = 增益（上升、护盾、不屈）  紫 = 特殊姿态（野兽形态、隐身）
- 造型统一：圆角方底 + 类别色细环 + 类别色亮色符号（小尺寸下也读得出轮廓）。
- 192 画布绘制 → LANCZOS 降到 96，抗锯齿。
"""
from PIL import Image, ImageDraw
import os

CELL = 192
COLS, ROWS = 9, 2   # 18 个图标（字母序，与 main.gd 的 STATUS_ICON_INDEX 一致）
OUT = os.path.join(os.path.dirname(__file__), "..", "assets", "ui", "status_icons.png")

BG = (16, 20, 28, 235)
CAT = {
    "control": (232, 163, 60),
    "debuff": (224, 90, 79),
    "buff": (82, 192, 122),
    "special": (180, 138, 232),
}
KEYS = [
    ("atk_down", "debuff"), ("atk_up", "buff"), ("beast", "special"), ("bleed", "debuff"),
    ("frost", "debuff"), ("guard", "buff"), ("haste", "buff"), ("illusion", "special"),
    ("incendiary", "debuff"), ("invisible", "special"), ("move_down", "debuff"), ("move_up", "buff"),
    ("poison", "debuff"), ("range_down", "debuff"), ("range_up", "buff"), ("root", "control"),
    ("stun", "control"), ("unyielding", "buff"),
]


def lighten(c, t=0.55):
    return tuple(int(c[i] * (1 - t) + 255 * t) for i in range(3)) + (255,)


def arrow(d, x, y, direction, color, w=11, h=20):
    """小三角箭头：direction=+1 朝下 / -1 朝上（含短柄）。"""
    s = 1 if direction > 0 else -1
    d.line([(x, y - s * h * 0.9), (x, y + s * h * 0.3)], fill=color, width=w)
    d.polygon([(x - h * 0.55, y + s * h * 0.2), (x + h * 0.55, y + s * h * 0.2), (x, y + s * h * 1.05)], fill=color)


def draw_icon(d, key, cat):
    c = lighten(CAT[cat])          # 符号用亮色
    c_solid = CAT[cat] + (255,)
    cx, cy = CELL // 2, CELL // 2
    bgc = BG[:3] + (255,)
    if key == "stun":
        d.ellipse([cx - 26, cy - 26, cx + 26, cy + 26], fill=c)
        for i in range(8):
            import math
            a = math.radians(i * 45)
            r0, r1 = 40, 68
            d.line([(cx + r0 * math.cos(a), cy + r0 * math.sin(a)), (cx + r1 * math.cos(a), cy + r1 * math.sin(a))], fill=c, width=12)
    elif key == "root":
        # 挂锁：锁梁 + 锁体 + 锁孔
        d.arc([cx - 36, cy - 76, cx + 36, cy + 4], 180, 360, fill=c, width=14)
        d.line([(cx - 36, cy - 36), (cx - 36, cy - 10)], fill=c, width=14)
        d.line([(cx + 36, cy - 36), (cx + 36, cy - 10)], fill=c, width=14)
        d.rounded_rectangle([cx - 46, cy - 14, cx + 46, cy + 58], radius=12, fill=c)
        d.ellipse([cx - 9, cy + 6, cx + 9, cy + 24], fill=bgc)
        d.rectangle([cx - 5, cy + 20, cx + 5, cy + 40], fill=bgc)
    elif key == "invisible":
        for i in range(3):
            a0 = i * 120 + 10
            d.arc([cx - 54, cy - 54, cx + 54, cy + 54], a0, a0 + 84, fill=c, width=12)
        d.ellipse([cx - 11, cy - 11, cx + 11, cy + 11], fill=c)
    elif key == "poison":
        # 毒滴：水滴 + 气泡
        d.polygon([(cx, cy - 62), (cx + 36, cy - 2), (cx - 36, cy - 2)], fill=c)
        d.ellipse([cx - 36, cy - 26, cx + 36, cy + 46], fill=c)
        d.ellipse([cx - 16, cy + 4, cx + 2, cy + 22], fill=bgc)
        d.ellipse([cx + 8, cy + 18, cx + 20, cy + 30], fill=bgc)
    elif key == "bleed":
        # 血滴三连（大 + 两小）
        d.polygon([(cx - 16, cy - 58), (cx + 10, cy - 18), (cx - 42, cy - 18)], fill=c)
        d.ellipse([cx - 42, cy - 34, cx + 10, cy + 22], fill=c)
        d.ellipse([cx + 20, cy + 6, cx + 44, cy + 30], fill=c)
        d.polygon([(cx + 32, cy - 12), (cx + 44, cy + 8), (cx + 20, cy + 8)], fill=c)
        d.ellipse([cx + 14, cy + 34, cx + 30, cy + 50], fill=c)
    elif key == "guard":
        d.polygon([(cx, cy - 62), (cx + 48, cy - 40), (cx + 48, cy + 6), (cx, cy + 62), (cx - 48, cy + 6), (cx - 48, cy - 40)], fill=c)
        d.line([(cx, cy - 40), (cx, cy + 40)], fill=bgc, width=9)
    elif key == "haste":
        # 加速：两个朝右的 V 形箭头（速度感）
        for dx in (-26, 14):
            d.line([(cx + dx, cy - 46), (cx + dx + 30, cy), (cx + dx, cy + 46)], fill=c, width=13, joint="curve")
    elif key == "illusion":
        # 幻象分身：两个错开的方框（复制 / 伪装）
        d.rounded_rectangle([cx - 50, cy - 44, cx + 10, cy + 16], radius=12, outline=c, width=11)
        d.rounded_rectangle([cx - 10, cy - 14, cx + 50, cy + 46], radius=12, outline=c, width=11)
        d.rounded_rectangle([cx - 10, cy - 14, cx + 50, cy + 46], radius=12, fill=bgc)
        d.line([(cx - 10, cy - 14), (cx + 10, cy + 16)], fill=c, width=0)
        d.rounded_rectangle([cx - 10, cy - 14, cx + 50, cy + 46], radius=12, outline=c, width=11)
        d.ellipse([cx + 10, cy + 6, cx + 30, cy + 26], fill=c)
    elif key == "beast":
        for off in (-30, 0, 30):
            d.polygon([(cx + off - 22, cy - 56), (cx + off - 4, cy - 56), (cx + off + 16, cy + 54), (cx + off - 2, cy + 54)], fill=c)
    elif key in ("atk_up", "atk_down"):
        # 剑（左）+ 箭头（右）
        d.polygon([(cx - 26, cy - 62), (cx - 12, cy - 44), (cx - 12, cy + 14), (cx - 40, cy + 14), (cx - 40, cy - 44)], fill=c)
        d.rectangle([cx - 52, cy + 14, cx, cy + 28], fill=c)
        d.rectangle([cx - 30, cy + 28, cx - 22, cy + 52], fill=c)
        arrow(d, cx + 34, cy - 6, 1 if key == "atk_down" else -1, c)
    elif key in ("move_up", "move_down"):
        s = 1 if key == "move_down" else -1
        for off in (-26, 22):
            d.line([(cx - 44, cy + off - s * 24), (cx, cy + off + s * 22), (cx + 44, cy + off - s * 24)], fill=c, width=16, joint="curve")
    elif key in ("range_up", "range_down"):
        # 准星（圆 + 四刻度 + 中心点）+ 右下角小箭头
        d.ellipse([cx - 52, cy - 52, cx + 52, cy + 52], outline=c, width=11)
        d.ellipse([cx - 10, cy - 10, cx + 10, cy + 10], fill=c)
        for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1)):
            d.line([(cx + dx * 52, cy + dy * 52), (cx + dx * 72, cy + dy * 72)], fill=c, width=11)
        arrow(d, cx + 46, cy + 42, 1 if key == "range_down" else -1, c, w=9, h=15)
    elif key == "incendiary":
        d.polygon([(cx, cy - 66), (cx + 28, cy - 18), (cx + 44, cy + 14), (cx + 30, cy + 48), (cx, cy + 62), (cx - 30, cy + 48), (cx - 44, cy + 14), (cx - 28, cy - 18)], fill=c)
        d.polygon([(cx, cy - 12), (cx + 20, cy + 22), (cx + 10, cy + 44), (cx - 10, cy + 44), (cx - 20, cy + 22)], fill=bgc)
        d.polygon([(cx, cy + 12), (cx + 8, cy + 30), (cx, cy + 42), (cx - 8, cy + 30)], fill=c)
    elif key == "frost":
        import math
        for i in range(3):
            a = math.radians(i * 60)
            x1, y1 = cx - 58 * math.cos(a), cy - 58 * math.sin(a)
            x2, y2 = cx + 58 * math.cos(a), cy + 58 * math.sin(a)
            d.line([(x1, y1), (x2, y2)], fill=c, width=12)
        for i in range(6):
            a = math.radians(i * 60 + 30)
            for r in (40,):
                px, py = cx + r * math.cos(a), cy + r * math.sin(a)
                for da in (-40, 40):
                    b = math.radians(i * 60 + 30 + da + 180)
                    d.line([(px, py), (px + 16 * math.cos(b), py + 16 * math.sin(b))], fill=c, width=8)
        d.ellipse([cx - 12, cy - 12, cx + 12, cy + 12], fill=c)
    elif key == "unyielding":
        d.polygon([(cx, cy - 58), (cx + 46, cy), (cx, cy + 58), (cx - 46, cy)], fill=c)
        d.polygon([(cx, cy - 30), (cx + 24, cy), (cx, cy + 30), (cx - 24, cy)], fill=bgc)
        d.polygon([(cx, cy - 12), (cx + 10, cy), (cx, cy + 12), (cx - 10, cy)], fill=c)


def main():
    ICON = 96
    sheet = Image.new("RGBA", (ICON * COLS, ICON * ROWS), (0, 0, 0, 0))
    for i, (key, cat) in enumerate(KEYS):
        cell = Image.new("RGBA", (CELL, CELL), (0, 0, 0, 0))
        d = ImageDraw.Draw(cell, "RGBA")
        # 圆角方底 + 类别色细环
        d.rounded_rectangle([12, 12, CELL - 12, CELL - 12], radius=44, fill=BG)
        d.rounded_rectangle([12, 12, CELL - 12, CELL - 12], radius=44, outline=CAT[cat] + (255,), width=9)
        draw_icon(d, key, cat)
        cell = cell.resize((ICON, ICON), Image.LANCZOS)
        sheet.paste(cell, ((i % COLS) * ICON, (i // COLS) * ICON))
    sheet.save(OUT)
    print("wrote", os.path.abspath(OUT), sheet.size)
    print("order:", [k for k, _ in KEYS])

    # 充能菱形点（3D 信息牌 & 底部名签共用）：亮 = 已充能（晶石紫），暗 = 空位
    def pip(on: bool):
        im = Image.new("RGBA", (192, 192), (0, 0, 0, 0))
        dd = ImageDraw.Draw(im)
        pts = [(96, 20), (172, 96), (96, 172), (20, 96)]
        if on:
            dd.polygon(pts, fill=(180, 138, 232, 255))
            dd.polygon([(96, 52), (140, 96), (96, 140), (52, 96)], fill=(226, 212, 255, 190))
        else:
            dd.polygon(pts, fill=(34, 28, 56, 190))
            dd.line(pts + [pts[0]], fill=(116, 98, 168, 210), width=12, joint="curve")
        return im.resize((48, 48), Image.LANCZOS)

    pip(True).save(os.path.join(os.path.dirname(__file__), "..", "assets", "ui", "pip_on.png"))
    pip(False).save(os.path.join(os.path.dirname(__file__), "..", "assets", "ui", "pip_off.png"))
    print("wrote pip_on.png / pip_off.png")


if __name__ == "__main__":
    main()
