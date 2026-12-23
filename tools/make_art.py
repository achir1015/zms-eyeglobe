#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""資料助秘眼動查詢遊戲：程式產生所有圖片（原創；地球影像取自 NASA Blue Marble，公有領域）。

* 程式圖示：眼睛（虹膜是真實地球）＋放大鏡 → icon.png、platform/icon*.png、platform/icon.ico、docs/icon.png、site/icon.png
* App 圖示：assets/icons/<id>.png
* 虛擬客廳的掛畫與窗景：assets/samples/photo_1.jpg、photo_2.jpg
用法：python tools/make_art.py
"""
import math
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFilter, ImageFont

ROOT = Path(__file__).resolve().parent.parent
FONT = str(ROOT / "assets" / "fonts" / "NotoSansTC.ttf")
ICONS = ROOT / "assets" / "icons"
SAMPLES = ROOT / "assets" / "samples"
W = (255, 255, 255, 255)


def font(size, bold=True):
    f = ImageFont.truetype(FONT, size)
    try:
        f.set_variation_by_axes([700 if bold else 400])
    except Exception:
        pass
    return f


def lerp(a, b, t):
    return tuple(int(a[i] + (b[i] - a[i]) * t) for i in range(len(a)))


def vgrad(w, h, top, bottom):
    im = Image.new("RGBA", (w, h))
    d = ImageDraw.Draw(im)
    for y in range(h):
        d.line([(0, y), (w, y)], fill=lerp(top, bottom, y / max(1, h - 1)) + (255,))
    return im


def globe(d, lat0=18.0, lon0=112.0):
    """正射投影的寫實地球（d 像素見方，透明背景）"""
    tex = np.asarray(Image.open(ROOT / "assets/earth/day_4k.jpg").convert("RGB")).astype(float) / 255
    h, w, _ = tex.shape
    y, x = np.mgrid[0:d, 0:d]
    X = (x + .5) / d * 2 - 1
    Y = 1 - (y + .5) / d * 2
    r2 = X * X + Y * Y
    Z = np.sqrt(np.clip(1 - r2, 0, 1))
    a = math.radians(lat0)
    y1 = Y * math.cos(a) + Z * math.sin(a)
    z1 = -Y * math.sin(a) + Z * math.cos(a)
    lat = np.arcsin(np.clip(y1, -1, 1))
    lon = np.arctan2(X, z1) + math.radians(lon0)
    u = ((lon / (2 * math.pi) + .5) % 1 * w).astype(int) % w
    v = np.clip(((.5 - lat / math.pi) * h).astype(int), 0, h - 1)
    c = tex[v, u] ** .85
    sun = np.array([-.45, .5, .74])
    l = np.clip(X * sun[0] + Y * sun[1] + Z * sun[2], 0, 1)
    c = c * (.18 + 1.45 * l[..., None])
    rim = (1 - Z) ** 2.6
    c = c * (1 - rim[..., None]) + np.array([.35, .65, 1.0]) * rim[..., None] * (.4 + .8 * l[..., None])
    al = np.clip((1 - np.sqrt(r2)) * d / 2, 0, 1)
    return Image.fromarray((np.dstack([np.clip(c, 0, 1), al]) * 255).astype(np.uint8), "RGBA")


def app_icon():
    S = 1024
    bg = vgrad(S, S, (10, 26, 58), (3, 7, 20))
    rng = np.random.default_rng(7)
    d = ImageDraw.Draw(bg)
    for _ in range(90):
        x, y, r = rng.integers(0, S), rng.integers(0, S), rng.choice([1, 1, 2, 3])
        d.ellipse([x - r, y - r, x + r, y + r], fill=(255, 255, 255, int(rng.integers(90, 230))))
    cx, cy, ew, eh = 500, 470, 440, 330
    pts = [(cx - ew * math.cos(math.pi * i / 180), cy - eh * math.sin(math.pi * i / 180) ** 1.2) for i in range(181)]
    pts += [(cx + ew * math.cos(math.pi * i / 180), cy + eh * .92 * math.sin(math.pi * i / 180) ** 1.2) for i in range(181)]
    mask = Image.new("L", (S, S), 0)
    ImageDraw.Draw(mask).polygon(pts, fill=255)
    glow = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    glow.paste((70, 170, 255, 210), mask=mask.filter(ImageFilter.GaussianBlur(38)))
    bg = Image.alpha_composite(bg, glow)
    # 眼白（上緣有眼皮陰影）
    white = vgrad(S, S, (176, 192, 208), (252, 253, 255))
    sh = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    ImageDraw.Draw(sh).line(pts[:181], fill=(10, 24, 50, 200), width=70)
    white = Image.alpha_composite(white, sh.filter(ImageFilter.GaussianBlur(26)))
    # 虹膜＝地球
    g = globe(560)
    halo = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    ImageDraw.Draw(halo).ellipse([cx - 300, cy - 300, cx + 300, cy + 300], fill=(20, 60, 110, 230))
    white = Image.alpha_composite(white, halo.filter(ImageFilter.GaussianBlur(8)))
    white.alpha_composite(g, (cx - 280, cy - 280))
    hl = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    ImageDraw.Draw(hl).ellipse([cx - 175, cy - 205, cx - 75, cy - 115], fill=(255, 255, 255, 220))
    white = Image.alpha_composite(white, hl.filter(ImageFilter.GaussianBlur(9)))
    bg.paste(white, (0, 0), mask)
    d = ImageDraw.Draw(bg)
    d.line(pts + [pts[0]], fill=(225, 240, 255, 255), width=14, joint="curve")
    # 放大鏡
    m = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    md = ImageDraw.Draw(m)
    mx, my, mr = 690, 640, 170
    a = math.radians(45)
    p0 = (mx + (mr + 14) * math.cos(a), my + (mr + 14) * math.sin(a))
    p1 = (mx + (mr + 210) * math.cos(a), my + (mr + 210) * math.sin(a))
    md.line([p0, p1], fill=(255, 178, 48, 255), width=74)
    md.ellipse([p1[0] - 37, p1[1] - 37, p1[0] + 37, p1[1] + 37], fill=(255, 178, 48, 255))
    md.ellipse([mx - mr, my - mr, mx + mr, my + mr], outline=(255, 255, 255, 255), width=34)
    shd = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    shd.paste((0, 0, 0, 170), mask=m.split()[3].filter(ImageFilter.GaussianBlur(16)))
    bg = Image.alpha_composite(bg, shd)
    lens = globe(int(mr * 2), 23.8, 121.0)
    big = Image.open(ROOT / "assets/earth/day_8k.jpg")
    k = 8192 / 360
    crop = big.crop((int((121 + 180 - 5) * k), int((90 - 23.8 - 5) * k), int((121 + 180 + 5) * k), int((90 - 23.8 + 5) * k))).resize((mr * 2, mr * 2), Image.LANCZOS)
    arr = np.clip((np.asarray(crop.convert("RGB")) / 255.0) ** .7 * 1.35, 0, 1)
    crop = Image.fromarray((arr * 255).astype(np.uint8))
    lm = Image.new("L", (mr * 2, mr * 2), 0)
    ImageDraw.Draw(lm).ellipse([6, 6, mr * 2 - 6, mr * 2 - 6], fill=255)
    bg.paste(crop, (mx - mr, my - mr), lm)
    bg = Image.alpha_composite(bg, m)
    img = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    rm = Image.new("L", (S, S), 0)
    ImageDraw.Draw(rm).rounded_rectangle([0, 0, S - 1, S - 1], 215, fill=255)
    img.paste(bg, (0, 0), rm)
    for p in ("platform", "docs", "site", "server/web"):
        (ROOT / p).mkdir(parents=True, exist_ok=True)
    img.resize((256, 256), Image.LANCZOS).save(ROOT / "icon.png")
    img.resize((512, 512), Image.LANCZOS).save(ROOT / "docs" / "icon.png")
    img.resize((512, 512), Image.LANCZOS).save(ROOT / "site" / "icon.png")
    for s in (16, 32, 48, 64, 128, 180, 192, 256, 512, 1024):
        img.resize((s, s), Image.LANCZOS).save(ROOT / "platform" / f"icon_{s}.png")
    img.save(ROOT / "platform" / "icon.ico", sizes=[(16, 16), (24, 24), (32, 32), (48, 48), (64, 64), (128, 128), (256, 256)])
    img.resize((256, 256), Image.LANCZOS).save(ROOT / "server" / "web" / "icon.png")


def g_tutor(d, s):
    d.rounded_rectangle([s * .2, s * .24, s * .8, s * .68], s * .1, fill=W)
    d.polygon([(s * .32, s * .66), (s * .3, s * .82), (s * .46, s * .67)], fill=W)
    d.polygon([(s * .43, s * .34), (s * .43, s * .58), (s * .62, s * .46)], fill=(240, 120, 40, 255))


def g_calib(d, s):
    c = s / 2
    for r, w in ((.3, 10), (.18, 10)):
        d.ellipse([c - s * r, c - s * r, c + s * r, c + s * r], outline=W, width=w)
    d.ellipse([c - 12, c - 12, c + 12, c + 12], fill=W)
    for a, b in (((c, s * .12), (c, s * .28)), ((c, s * .72), (c, s * .88)), ((s * .12, c), (s * .28, c)), ((s * .72, c), (s * .88, c))):
        d.line([a, b], fill=W, width=10)


def g_search(d, s):
    d.ellipse([s * .2, s * .2, s * .6, s * .6], outline=W, width=14)
    d.line([(s * .55, s * .55), (s * .78, s * .78)], fill=W, width=20)


def g_account(d, s):
    d.ellipse([s * .36, s * .18, s * .64, s * .46], fill=W)
    d.pieslice([s * .2, s * .5, s * .8, s * 1.1], 180, 360, fill=W)


def g_report(d, s):
    for i, h in enumerate((.3, .5, .4, .62)):
        x = s * (.22 + i * .15)
        d.rounded_rectangle([x, s * (.8 - h), x + s * .1, s * .8], 8, fill=W)
    d.line([(s * .18, s * .82), (s * .82, s * .82)], fill=W, width=8)


def g_settings(d, s):
    c = s / 2
    for i in range(8):
        a = i * math.pi / 4
        x, y = c + math.cos(a) * s * .27, c + math.sin(a) * s * .27
        d.ellipse([x - s * .08, y - s * .08, x + s * .08, y + s * .08], fill=W)
    d.ellipse([c - s * .26, c - s * .26, c + s * .26, c + s * .26], fill=W)
    d.ellipse([c - s * .11, c - s * .11, c + s * .11, c + s * .11], fill=(110, 116, 124, 255))


def g_about(d, s):
    c = s / 2
    d.ellipse([s * .2, s * .2, s * .8, s * .8], outline=W, width=11)
    d.ellipse([c - 13, s * .3, c + 13, s * .3 + 26], fill=W)
    d.rounded_rectangle([c - 11, s * .44, c + 11, s * .7], 8, fill=W)


def g_env(d, s):
    d.rounded_rectangle([s * .2, s * .2, s * .8, s * .8], 26, outline=W, width=10)
    d.line([(s * .5, s * .2), (s * .5, s * .8)], fill=W, width=8)
    d.line([(s * .2, s * .5), (s * .8, s * .5)], fill=W, width=8)
    d.ellipse([s * .58, s * .27, s * .72, s * .41], fill=(255, 230, 140, 255))


def g_seek(d, s):
    # 圖釘＋準星
    c = s * .5
    d.ellipse([c - s * .19, s * .17, c + s * .19, s * .55], fill=W)
    d.polygon([(c - s * .165, s * .45), (c + s * .165, s * .45), (c, s * .76)], fill=W)
    d.ellipse([c - s * .075, s * .285, c + s * .075, s * .435], fill=(215, 50, 40, 255))
    d.arc([s * .24, s * .68, s * .76, s * .88], 200, 340 + 360, fill=(255, 255, 255, 190), width=9)


def g_person(d, s):
    d.ellipse([s * .38, s * .2, s * .62, s * .44], fill=W)
    d.pieslice([s * .25, s * .48, s * .75, s * .98], 180, 360, fill=W)
    d.text((s * .77, s * .32), "?", font=font(int(s * .3)), fill=W, anchor="mm")


def g_typing(d, s):
    d.rounded_rectangle([s * .15, s * .24, s * .53, s * .62], 24, fill=W)
    d.text((s * .34, s * .425), "ㄅ", font=font(int(s * .25)), fill=(120, 60, 190, 255), anchor="mm")
    d.rounded_rectangle([s * .47, s * .42, s * .85, s * .8], 24, fill=(255, 225, 140, 255))
    d.text((s * .66, s * .605), "A", font=font(int(s * .26)), fill=(90, 40, 150, 255), anchor="mm")


def g_sync(d, s):
    d.rounded_rectangle([s * .16, s * .28, s * .56, s * .56], 14, outline=W, width=10)
    d.line([(s * .27, s * .64), (s * .45, s * .64)], fill=W, width=10)
    d.rounded_rectangle([s * .5, s * .5, s * .86, s * .74], 40, fill=W)
    d.ellipse([s * .555, s * .565, s * .655, s * .675], fill=(30, 110, 170, 255))
    d.ellipse([s * .705, s * .565, s * .805, s * .675], fill=(30, 110, 170, 255))
    for r in (.10, .17):
        d.arc([s * (.66 - r), s * (.42 - r), s * (.66 + r), s * (.42 + r)], 290, 355, fill=W, width=9)


APPS = [
    ("tutor", (255, 168, 60), (232, 96, 30), g_tutor),
    ("calib", (40, 200, 190), (14, 120, 140), g_calib),
    ("explore", (60, 120, 210), (8, 24, 70), None),
    ("search", (110, 220, 160), (20, 150, 110), g_search),
    ("seek", (255, 130, 90), (205, 50, 50), g_seek),
    ("person", (240, 190, 90), (190, 120, 30), g_person),
    ("typing", (170, 110, 250), (100, 50, 200), g_typing),
    ("sync", (90, 190, 240), (30, 100, 180), g_sync),
    ("account", (130, 150, 180), (70, 86, 120), g_account),
    ("report", (90, 210, 200), (20, 130, 150), g_report),
    ("settings", (168, 174, 182), (100, 106, 116), g_settings),
    ("env", (120, 200, 240), (60, 120, 200), g_env),
    ("about", (80, 120, 200), (30, 60, 140), g_about),
]


def app_icons():
    ICONS.mkdir(parents=True, exist_ok=True)
    s = 512
    for name, a, b, f in APPS:
        im = vgrad(s, s, a, b)
        if f is None:
            im.alpha_composite(globe(int(s * .78), 20, 118), (int(s * .11), int(s * .11)))
        else:
            f(ImageDraw.Draw(im), s)
        hi = Image.new("RGBA", (s, s), (0, 0, 0, 0))
        ImageDraw.Draw(hi).ellipse([-s * .2, -s * .62, s * 1.2, s * .4], fill=(255, 255, 255, 26))
        im = Image.alpha_composite(im, hi)
        m = Image.new("L", (s, s), 0)
        ImageDraw.Draw(m).ellipse([2, 2, s - 3, s - 3], fill=255)
        o = Image.new("RGBA", (s, s), (0, 0, 0, 0))
        o.paste(im, (0, 0), m)
        o.resize((256, 256), Image.LANCZOS).save(ICONS / f"{name}.png")


def room_pictures():
    SAMPLES.mkdir(parents=True, exist_ok=True)
    t = Image.open(ROOT / "assets/earth/day_4k.jpg").convert("RGB")
    w, h = t.size
    t = t.crop((int(w * .08), int(h * .1), int(w * .98), int(h * .88))).resize((1100, 700), Image.LANCZOS)
    t.save(SAMPLES / "photo_1.jpg", quality=88)
    import cv2
    p = cv2.imdecode(np.fromfile(str(ROOT / "assets/sky/day.hdr"), np.uint8), cv2.IMREAD_UNCHANGED)
    h, w, _ = p.shape
    c = p[int(h * .30):int(h * .56), int(w * .1):int(w * .5)]
    c = np.clip(c / (1 + c * .55), 0, 1) ** (1 / 2.2)
    Image.fromarray((c[..., ::-1] * 255).astype(np.uint8)).resize((1600, 600), Image.LANCZOS).save(SAMPLES / "photo_2.jpg", quality=88)


if __name__ == "__main__":
    app_icon()
    app_icons()
    room_pictures()
    print("ok")
