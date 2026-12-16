#!/usr/bin/env python3
"""重新生成嵌入字体子集 assets/fonts/CJK.ttf（Noto Sans SC，SIL OFL，可再分发）。

扫描 scenes/ src/ 下全部 .gd 源码里出现过的字符（含注释，宁多勿漏）+ 常用标点 + 现有子集已有字符，
从完整 Noto Sans SC 里裁出来。新增任何会显示的中文文案之后，重跑一次：

    python3 scripts/subset_font.py /path/to/NotoSansSC-Regular.ttf

不在源字体里的符号（❤ ⚔ 之类 emoji）会被跳过，运行时回退到引擎默认字体。
"""
import sys, glob
from fontTools import subset
from fontTools.ttLib import TTFont

src = sys.argv[1] if len(sys.argv) > 1 else "/tmp/mm_font/NotoSansSC-Regular.ttf"
out = "assets/fonts/CJK.ttf"

chars = set(chr(c) for c in range(0x20, 0x7F))
chars |= set("，。、；：！？“”‘’（）【】《》—…·×÷±≈→←↑↓●○◆◇■□▲△▼▽★☆✓✗−∓")
for pattern in ("scenes/*.gd", "src/**/*.gd"):
    for p in glob.glob(pattern, recursive=True):
        chars |= set(open(p, encoding="utf-8").read())
try:
    chars |= set(chr(c) for c in TTFont(out).getBestCmap())
except Exception:
    pass
chars = {c for c in chars if c.isprintable() and ord(c) >= 0x20}

opts = subset.Options()
opts.layout_features = ["kern", "liga", "locl"]
opts.name_IDs = ["*"]
opts.notdef_outline = True
font = subset.load_font(src, opts)
s = subset.Subsetter(opts)
s.populate(text="".join(sorted(chars)))
s.subset(font)
subset.save_font(font, out, opts)
print("子集字符数:", len(TTFont(out).getBestCmap()))
