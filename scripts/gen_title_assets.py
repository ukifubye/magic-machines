#!/usr/bin/env python3
"""标题画面贴图生成（可重复执行，产物直接进 assets/ui/）。

原则：
- 背景是「舞台」不是主角：中性深蓝底 + 三处低饱和径向光（左冷青给龙族、右暖金给精灵、
  中紫给晶石），星点稀疏，四周暗角收边，底部压暗做文字 scrim（保证底部小字可读）。
- 立绘做「退后一层」处理：源图底部带半透明灰白地面残留，深色底上会露白块 →
  底部渐隐 + 杀掉底部中性亮色像素，输出 *_title.png 清理版（不动源图）。
- 龙族按钮补 hover / pressed 两张状态贴图（原贴图三态同一张，悬停无反馈）。

用法: python3 scripts/gen_title_assets.py [输出目录，默认 assets/ui]
"""
import sys
from pathlib import Path

import numpy as np
from PIL import Image, ImageFilter

OUT = Path(sys.argv[1] if len(sys.argv) > 1 else "assets/ui")
SRC_CHAR = {
    "mechanical_dragon_lord.png": "title_dragon.png",
    "elf_queen.png": "title_elf.png",
}

CYAN = np.array([111, 212, 232], dtype=np.float32) / 255.0
GOLD = np.array([230, 196, 118], dtype=np.float32) / 255.0
VIOLET = np.array([170, 135, 230], dtype=np.float32) / 255.0


def make_bg(w=1920, h=1080, seed=7):
    """标题背景：深蓝底 + 三色径向光 + 星点 + 暗角 + 底部 scrim。"""
    rng = np.random.default_rng(seed)
    yy, xx = np.mgrid[0:h, 0:w].astype(np.float32)
    base = np.array([10, 13, 20], dtype=np.float32) / 255.0
    img = np.ones((h, w, 3), dtype=np.float32) * base

    def radial(cx, cy, radius, color, strength):
        d = np.hypot(xx - cx * w, yy - cy * h) / radius
        fall = np.clip(1.0 - d, 0.0, 1.0) ** 2.0
        return color[None, None, :] * (fall * strength)[..., None]

    img += radial(0.16, 0.72, 0.46 * w, CYAN, 0.22)      # 左下：机械龙族冷光
    img += radial(0.84, 0.72, 0.46 * w, GOLD, 0.20)      # 右下：精灵暖光
    img += radial(0.50, 0.42, 0.40 * w, VIOLET, 0.16)    # 中央：晶石紫晕

    # 星点：稀疏、偏冷白；越靠中央越淡（避免干扰标题可读性）
    n = 170
    xs = rng.uniform(0, w, n)
    ys = rng.uniform(0, h * 0.86, n)
    for x, y in zip(xs, ys):
        r = float(rng.uniform(0.6, 1.6))
        a = float(rng.uniform(0.12, 0.55))
        dc = np.hypot((x - w * 0.5) / (w * 0.5), (y - h * 0.42) / (h * 0.5))
        a *= min(1.0, max(0.25, dc))
        x0, x1 = max(0, int(x - 4)), min(w, int(x + 5))
        y0, y1 = max(0, int(y - 4)), min(h, int(y + 5))
        gy, gx = np.mgrid[y0:y1, x0:x1].astype(np.float32)
        dot = np.exp(-((gx - x) ** 2 + (gy - y) ** 2) / (2 * (r * 0.8) ** 2))
        tint = np.array([0.85, 0.92, 1.0], dtype=np.float32)
        img[y0:y1, x0:x1] += dot[..., None] * tint[None, None, :] * (a * 0.9)

    # 暗角：向四角压暗
    cn = np.hypot((xx - w * 0.5) / (w * 0.5), (yy - h * 0.5) / (h * 0.5)) / np.sqrt(2.0)
    img *= (1.0 - 0.45 * np.clip(cn, 0, 1) ** 2.2)[..., None]

    # 底部 scrim：下 30% 逐渐压暗，托住剧情文案与次级按钮
    t = np.clip((yy / h - 0.68) / 0.32, 0.0, 1.0)
    img *= (1.0 - 0.55 * (t * t * (3 - 2 * t)))[..., None]

    # 抖动噪声防色带
    img += rng.uniform(-0.5, 0.5, img.shape).astype(np.float32) / 255.0
    return Image.fromarray((np.clip(img, 0, 1) * 255.0 + 0.5).astype(np.uint8), "RGB")


def make_glow(size=512):
    """白色柔光（径向 alpha 衰减），用 modulate 染成阵营色。"""
    yy, xx = np.mgrid[0:size, 0:size].astype(np.float32)
    c = (size - 1) / 2.0
    r = np.clip(np.hypot(xx - c, yy - c) / c, 0.0, 1.0)
    a = (1.0 - r) ** 2.4
    rgba = np.dstack([np.ones((size, size, 3), np.float32), a])
    return Image.fromarray((np.clip(rgba, 0, 1) * 255.0 + 0.5).astype(np.uint8), "RGBA")


def clean_char(src: Path, dst: Path):
    """立绘清理：杀掉底部「灰白低饱和」的地面残留像素，再做底部渐隐。

    源图是抠图 + 半透明地板阴影：地面像素是低饱和灰白（mx 0.5–0.9），身体是深色装甲/
    裙摆（mx 通常 <0.45）或带色发光件（sat 高）。据此按列不变量（纯像素判定）削 alpha，
    再叠一层底部渐隐，让立绘自然溶进深色背景。
    """
    arr = np.asarray(Image.open(src).convert("RGBA")).astype(np.float32) / 255.0
    h, w = arr.shape[:2]
    rgb, a = arr[..., :3], arr[..., 3]
    y = np.linspace(0.0, 1.0, h, dtype=np.float32)[:, None]

    mx = rgb.max(-1)
    mn = rgb.min(-1)
    sat = (mx - mn) / np.maximum(mx, 1e-4)

    # 不做轮廓切割（逐列剪会把尾巴高光/脚爪误伤出硬边），改用「底部渐隐 + 底部去白」
    # 两条柔和处理：白地面在 74%→99% 的渐隐里化进背景，半透明灰白残留再做一次去饱和压 alpha。
    zone = np.clip((y - 0.70) / 0.10, 0.0, 1.0)
    pale = np.clip((mx - 0.36) / 0.12, 0.0, 1.0) * np.clip(1.0 - sat / 0.45, 0.0, 1.0)
    kill = 1.0 - zone * pale

    t = np.clip((1.0 - y) / (1.0 - 0.74), 0.0, 1.0)
    fade = t * t * (3.0 - 2.0 * t)

    out = np.dstack([rgb, a * kill * fade])
    Image.fromarray((np.clip(out, 0, 1) * 255.0 + 0.5).astype(np.uint8), "RGBA").save(dst)


def dragon_button_states(src: Path):
    """从 btn_dragon.png 生成 hover（提亮 + 冷青外发光）与 pressed（压暗）。"""
    im = Image.open(src).convert("RGBA")
    arr = np.asarray(im).astype(np.float32) / 255.0
    rgb, a = arr[..., :3], arr[..., 3]

    # hover
    bright = np.clip(rgb * 1.45 + 0.05, 0.0, 1.0)
    body = Image.fromarray((np.dstack([bright, a]) * 255.0 + 0.5).astype(np.uint8), "RGBA")
    alpha_img = Image.fromarray((a * 255.0).astype(np.uint8), "L").filter(ImageFilter.GaussianBlur(7))
    glow_a = np.asarray(alpha_img).astype(np.float32) / 255.0 * 0.85
    glow_rgb = np.ones_like(glow_a)[..., None] * CYAN[None, None, :]
    glow = Image.fromarray(
        (np.dstack([glow_rgb, glow_a]) * 255.0 + 0.5).astype(np.uint8), "RGBA")
    hover = glow.copy()
    hover.alpha_composite(body)
    hover.save(OUT / "btn_dragon_hover.png")

    # pressed
    dark = np.clip(rgb * 0.72, 0.0, 1.0)
    Image.fromarray((np.dstack([dark, a]) * 255.0 + 0.5).astype(np.uint8), "RGBA").save(OUT / "btn_dragon_pressed.png")


if __name__ == "__main__":
    OUT.mkdir(parents=True, exist_ok=True)
    make_bg().save(OUT / "title_bg.png", optimize=True)
    make_glow().save(OUT / "glow_soft.png")
    for src_name, dst_name in SRC_CHAR.items():
        src = OUT / src_name
        if not src.exists():
            print("skip (missing source):", src)
            continue
        clean_char(src, OUT / dst_name)
    if (OUT / "btn_dragon.png").exists():
        dragon_button_states(OUT / "btn_dragon.png")
    print("done ->", OUT)
