#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""Meta Horizon 商店素材。用法：python -X utf8 tools/make_store.py → ../build/store/meta/
截圖先用 dev/run.sh … --shot-hd 拍到 ../build/store/shots/s1..s5.png（2560×1440，實際畫面，不加字）。
Meta 規定：封面只能有名稱（不放標語）、上下 20% 不放字、截圖不加任何字或標誌。"""
from pathlib import Path
from PIL import Image, ImageDraw, ImageEnhance, ImageFilter, ImageFont

ROOT = Path(__file__).resolve().parent.parent
SH = ROOT.parent / "build/store/shots"
OUT = ROOT.parent / "build/store/meta"
FONT = str(ROOT / "assets/fonts/NotoSansTC.ttf")
TITLE = ("資料助秘", "眼動查詢遊戲")


def font(s):
    f = ImageFont.truetype(FONT, s)
    f.set_variation_by_axes([800])
    return f


def cover(w, h, src, cx, cy, hero=False, bg=True):
    """bg=False：透明底標誌"""
    if bg:
        im = Image.open(SH / src).convert("RGB")
        k = max(w / im.width, h / im.height)
        im = im.resize((round(im.width * k), round(im.height * k)), Image.LANCZOS)
        x, y = round((im.width - w) * cx), round((im.height - h) * cy)
        im = ImageEnhance.Brightness(im.crop((x, y, x + w, y + h))).enhance(1.0).convert("RGBA")
    else:
        im = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    wide = w / h > 1.4
    if wide:
        s1 = int(h * (0.20 if hero or not bg else 0.155))
    else:
        s1 = int(w * 0.122)
    s0 = int(s1 * 0.62)
    f0, f1 = font(s0), font(s1)
    d = ImageDraw.Draw(im)
    tot = s0 * 1.35 + s1 * 1.2
    y0 = (h - tot) / 2
    lay = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    ld = ImageDraw.Draw(lay)
    for t, f, y in ((TITLE[0], f0, y0), (TITLE[1], f1, y0 + s0 * 1.35)):
        x = (w - d.textlength(t, font=f)) / 2
        ld.text((x, y), t, font=f, fill=(0, 0, 0, 255))
    sh = lay.filter(ImageFilter.GaussianBlur(s1 * 0.16))
    if bg:
        for _ in range(3):
            im.alpha_composite(sh)
    d = ImageDraw.Draw(im)
    for t, f, y, c in ((TITLE[0], f0, y0, (255, 214, 150)), (TITLE[1], f1, y0 + s0 * 1.35, (255, 255, 255))):
        d.text(((w - d.textlength(t, font=f)) / 2, y), t, font=f, fill=c)
    return im if not bg else im.convert("RGB")


def main():
    (OUT / "screenshots").mkdir(parents=True, exist_ok=True)
    cover(2560, 1440, "bg.png", .5, .5).save(OUT / "Cover_Landscape_2560x1440.png")
    cover(1440, 1440, "bg.png", .5, .5).save(OUT / "Cover_Square_1440x1440.png")
    cover(1008, 1440, "bg.png", .5, .5).save(OUT / "Cover_Portrait_1008x1440.png")
    cover(3000, 900, "bg.png", .5, .42, True).save(OUT / "Hero_3000x900.png")
    cover(9000, 1440, "bg.png", .5, .5, bg=False).crop(cover(9000, 1440, "bg.png", .5, .5, bg=False).getbbox()).save(OUT / "Logo_transparent.png")
    ic = Image.open(ROOT / "platform/icon_1024.png").convert("RGBA")
    # 圖示要直角實心：角落用邊緣顏色補滿
    bg = Image.new("RGBA", ic.size)
    for y in range(ic.height):
        x = next((i for i in range(512) if ic.getpixel((i, y))[3] > 250), 512) + 3
        bg.paste(ic.getpixel((min(x, 1023), y))[:3] + (255,), (0, y, ic.width, y + 1))
    bg.alpha_composite(ic)
    bg.convert("RGB").resize((512, 512), Image.LANCZOS).save(OUT / "Icon_512x512.png")
    for i in range(1, 6):
        Image.open(SH / f"s{i}.png").convert("RGB").resize((2560, 1440), Image.LANCZOS).save(OUT / "screenshots" / f"{i}_2560x1440.png")
    for p in sorted(OUT.rglob("*.png")):
        im = Image.open(p)
        print(p.relative_to(OUT), im.size, im.mode, p.stat().st_size // 1024, "KB")


main()
