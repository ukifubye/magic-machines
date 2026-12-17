#!/usr/bin/env python3
"""生成三个模式图标：AI（CPU 芯片）、热座（双人）、联机（地球）。26x26 线框、单色浅灰。"""
from PIL import Image, ImageDraw

S = 4
W = 26 * S          # 104 超采样
L = 2 * S           # 描边 8
C = (201, 212, 224, 255)  # #c9d4e0


def canvas():
    img = Image.new("RGBA", (W, W), (0, 0, 0, 0))
    return img, ImageDraw.Draw(img)


# AI：CPU 芯片（外框 + die + 四边引脚）
img, d = canvas()
d.rounded_rectangle([8, 8, 96, 96], radius=14, outline=C, width=L)
d.rectangle([40, 40, 64, 64], outline=C, width=L)
for x in (28, 52, 76):
    d.line([x, 0, x, 8], fill=C, width=L)
    d.line([x, 96, x, 104], fill=C, width=L)
for y in (28, 52, 76):
    d.line([0, y, 8, y], fill=C, width=L)
    d.line([96, y, 104, y], fill=C, width=L)
img.resize((26, 26), Image.LANCZOS).save("assets/ui/icon_ai.png")

# 热座：双人（两个头 + 两个肩碗）
img, d = canvas()
d.ellipse([24, 12, 48, 36], outline=C, width=L)
d.arc([18, 40, 58, 92], 180, 360, fill=C, width=L)
d.ellipse([56, 12, 80, 36], outline=C, width=L)
d.arc([46, 40, 86, 92], 180, 360, fill=C, width=L)
img.resize((26, 26), Image.LANCZOS).save("assets/ui/icon_hotseat.png")

# 联机：地球（圆 + 赤道 + 经纬线）
img, d = canvas()
d.ellipse([12, 12, 92, 92], outline=C, width=L)
d.line([12, 52, 92, 52], fill=C, width=L)
d.ellipse([32, 12, 72, 92], outline=C, width=L)
d.ellipse([12, 32, 92, 72], outline=C, width=L)
img.resize((26, 26), Image.LANCZOS).save("assets/ui/icon_online.png")

print("done")
