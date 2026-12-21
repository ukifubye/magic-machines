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
# GB2312 全表汉字（区位 16-87 区，共 6763 字）：昵称等玩家运行时输入的字无法靠扫描源码覆盖。
# 注意人名常用字（鑫/淼/垚/靓…）多落在二级区（56-87），只扩一级（3755）仍会缺，故直接扩全表彻底解决。
for _qu in range(16, 88):
    for _wei in range(1, 95):
        try:
            chars.add(bytes([0xA0 + _qu, 0xA0 + _wei]).decode("gb2312"))
        except Exception:
            pass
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

# ── 注入 Noto Sans SC 没有的字形（撤销符号 ↶/↺ 来自 DejaVu、⎌ 来自 Noto Sans Symbols），都是 OFL。
# 源字体放 /tmp/mm_font/（不入库）；找不到就跳过（图标会退回引擎默认字体）。
import os


def _inject_from(src_font, unicodes):
    if not os.path.exists(src_font):
        return
    tmp = "/tmp/mm_font/_inject_tmp.ttf"
    o2 = subset.Options()
    o2.layout_features = ["*"]
    o2.name_IDs = ["*"]
    o2.notdef_outline = True
    f2 = subset.load_font(src_font, o2)
    s2 = subset.Subsetter(o2)
    s2.populate(unicodes=list(unicodes))
    s2.subset(f2)
    subset.save_font(f2, tmp, o2)
    base = TTFont(out)
    sym = TTFont(tmp)
    sym_cmap = sym.getBestCmap()
    _ = base["glyf"].glyphs
    _ = sym["glyf"].glyphs
    _ = base["hmtx"].metrics
    _ = sym["hmtx"].metrics
    order = base.getGlyphOrder()
    for cp in unicodes:
        if cp not in sym_cmap:
            continue
        g = sym_cmap[cp]
        base["glyf"].glyphs[g] = sym["glyf"].glyphs[g]
        base["hmtx"].metrics[g] = sym["hmtx"].metrics[g]
        for t in base["cmap"].tables:
            if t.isUnicode():
                t.cmap[cp] = g
        if g not in order:
            order.append(g)
    base.setGlyphOrder(order)
    base["maxp"].numGlyphs = len(order)
    base.save(out)


_inject_from("/tmp/mm_font/dejavu_sans/dejavu-sans-ttf-2.37/ttf/DejaVuSans.ttf", {0x21B6, 0x21BA})
_inject_from("/tmp/mm_font/NotoSansSymbols.ttf", {0x238C})
print("最终字符数:", len(TTFont(out).getBestCmap()))
