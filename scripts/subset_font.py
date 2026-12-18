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

# ── 注入 ↶(U+21B6)/↺(U+21BA)：Noto Sans SC 无这些「撤销」符号字形，从 DejaVu Sans（OFL）抠进来。
# DejaVu 源字体放 /tmp/mm_font/（不入库）；找不到就跳过（撤销图标会退回引擎默认字体）。
import os
_DEJAVU = "/tmp/mm_font/dejavu_sans/dejavu-sans-ttf-2.37/ttf/DejaVuSans.ttf"
if os.path.exists(_DEJAVU):
    _tmp = "/tmp/mm_font/_undo_symbols.ttf"
    o2 = subset.Options()
    o2.layout_features = ["*"]
    o2.name_IDs = ["*"]
    o2.notdef_outline = True
    f2 = subset.load_font(_DEJAVU, o2)
    s2 = subset.Subsetter(o2)
    s2.populate(unicodes=[0x21B6, 0x21BA])
    s2.subset(f2)
    subset.save_font(f2, _tmp, o2)
    base = TTFont(out)
    sym = TTFont(_tmp)
    sym_cmap = sym.getBestCmap()
    _ = base["glyf"].glyphs
    _ = sym["glyf"].glyphs
    _ = base["hmtx"].metrics
    _ = sym["hmtx"].metrics
    order = base.getGlyphOrder()
    for _cp in (0x21B6, 0x21BA):
        _g = sym_cmap[_cp]
        base["glyf"].glyphs[_g] = sym["glyf"].glyphs[_g]
        base["hmtx"].metrics[_g] = sym["hmtx"].metrics[_g]
        for _t in base["cmap"].tables:
            if _t.isUnicode():
                _t.cmap[_cp] = _g
        if _g not in order:
            order.append(_g)
    base.setGlyphOrder(order)
    base["maxp"].numGlyphs = len(order)
    base.save(out)
    print("已注入 ↶/↺，最终字符数:", len(TTFont(out).getBestCmap()))
