# -*- coding: utf-8 -*-
"""地球貼圖與國界：NASA GIBS（Blue Marble、夜間燈光，公共領域）拼成等距圓柱投影；國界取自 OpenFreeMap／OpenStreetMap 向量圖磚。
輸出 assets/earth/day_8k.jpg、day_4k.jpg、night_4k.jpg、borders.json。用法：python -X utf8 tools/make_earth.py"""
import gzip, io, json, math, os, struct, sys, time, urllib.request
from concurrent.futures import ThreadPoolExecutor
from PIL import Image
import numpy as np
Image.MAX_IMAGE_PIXELS = None
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, "assets", "earth"); os.makedirs(OUT, exist_ok=True)
UA = {"User-Agent": "EyeQueryGame/1.0 (offline data builder)"}
def get(u):
    for k in range(5):
        try:
            with urllib.request.urlopen(urllib.request.Request(u, headers=UA), timeout=40) as r:
                b = r.read(); return gzip.decompress(b) if b[:2] == b"\x1f\x8b" else b
        except urllib.error.HTTPError as e:
            if e.code in (404, 204): return b""
            time.sleep(1 + k)
        except Exception: time.sleep(1 + k)
    raise SystemExit("下載失敗 " + u)
def mosaic(layer, z, ext):
    n = 2 ** z; im = Image.new("RGB", (n * 256, n * 256))
    lv = {"BlueMarble_ShadedRelief_Bathymetry": 8, "VIIRS_CityLights_2012": 8}[layer]
    def one(xy):
        x, y = xy
        return x, y, get("https://gibs.earthdata.nasa.gov/wmts/epsg3857/best/%s/default/%sGoogleMapsCompatible_Level%d/%d/%d/%d.%s" % (layer, "", lv, z, y, x, ext))
    with ThreadPoolExecutor(12) as ex:
        for x, y, b in ex.map(one, [(x, y) for x in range(n) for y in range(n)]):
            if b: im.paste(Image.open(io.BytesIO(b)).convert("RGB"), (x * 256, y * 256))
    return im
def to_equirect(im, w):
    """Web Mercator → 等距圓柱（逐列取樣）；85 度以上用最邊緣的列延伸"""
    a = np.asarray(im.resize((w, im.height), Image.LANCZOS)).astype(np.float32); h = w // 2; H = a.shape[0]
    lat = np.radians(90 - (np.arange(h) + .5) * 180 / h).clip(-1.4844, 1.4844)
    y = (1 - np.log(np.tan(lat) + 1 / np.cos(lat)) / math.pi) / 2 * H - .5
    y0 = np.floor(y).astype(int).clip(0, H - 2); f = (y - y0).clip(0, 1)[:, None, None]
    return Image.fromarray((a[y0] * (1 - f) + a[y0 + 1] * f).astype(np.uint8))
# ---- 向量圖磚（protobuf）
def varint(b, i):
    r = s = 0
    while True:
        c = b[i]; i += 1; r |= (c & 127) << s; s += 7
        if c < 128: return r, i
def fields(b):
    i = 0
    while i < len(b):
        k, i = varint(b, i); t = k & 7
        if t == 0: v, i = varint(b, i)
        elif t == 2: n, i = varint(b, i); v = b[i:i+n]; i += n
        elif t == 5: v = b[i:i+4]; i += 4
        else: v = b[i:i+8]; i += 8
        yield k >> 3, v
def packed(b):
    i = 0; o = []
    while i < len(b): v, i = varint(b, i); o.append(v)
    return o
def borders(z=4):
    tpl = json.loads(get("https://tiles.openfreemap.org/planet"))["tiles"][0]; n = 2 ** z; lines = []
    def one(xy): return xy, get(tpl.format(z=z, x=xy[0], y=xy[1]))
    with ThreadPoolExecutor(10) as ex: tiles = list(ex.map(one, [(x, y) for x in range(n) for y in range(n)]))
    for (tx, ty), b in tiles:
        for f, layer in fields(b):
            if f != 3: continue
            L = list(fields(layer)); name = next(v for k, v in L if k == 1).decode()
            if name != "boundary": continue
            keys = [v.decode() for k, v in L if k == 3]; vals = []
            for k, v in L:
                if k == 4:
                    q = list(fields(v)); vals.append(((q[0][1] >> 1) ^ -(q[0][1] & 1)) if q and q[0][0] == 6 else (q[0][1] if q else None))   # 欄位 6 是 zigzag 整數
            ext = next((v for k, v in L if k == 5), 4096)
            for k, v in L:
                if k != 2: continue
                F = dict((a, c) for a, c in fields(v)); tg = packed(F.get(2, b""))
                pr = {keys[tg[i]]: vals[tg[i+1]] for i in range(0, len(tg), 2)}
                if pr.get("admin_level") != 2 or pr.get("maritime") == 1: continue
                g = packed(F[4]); i = 0; x = y = 0; cur = []
                while i < len(g):
                    c = g[i]; i += 1; op = c & 7; cnt = c >> 3
                    for _ in range(cnt if op != 7 else 0):
                        dx = (g[i] >> 1) ^ -(g[i] & 1); dy = (g[i+1] >> 1) ^ -(g[i+1] & 1); i += 2; x += dx; y += dy
                        if op == 1:
                            if len(cur) > 1: lines.append(cur)
                            cur = []
                        lon = (tx + x / ext) / n * 360 - 180; lat = math.degrees(math.atan(math.sinh(math.pi * (1 - 2 * (ty + y / ext) / n))))
                        cur.append((round(lon, 2), round(lat, 2)))
                if len(cur) > 1: lines.append(cur)
    # 去重、簡化
    out = []
    for l in lines:
        s = [l[0]]
        for p in l[1:-1]:
            if abs(p[0] - s[-1][0]) + abs(p[1] - s[-1][1]) > .12: s.append(p)
        s.append(l[-1])
        if s[0] != s[-1] or len(s) > 2: out.append([c for p in s for c in p])
    json.dump(out, open(os.path.join(OUT, "borders.json"), "w"), separators=(",", ":")); print("國界線", len(out), os.path.getsize(os.path.join(OUT, "borders.json")))
def day():
    e = to_equirect(mosaic("BlueMarble_ShadedRelief_Bathymetry", 5, "jpeg"), 8192)
    e.save(os.path.join(OUT, "day_8k.jpg"), quality=88); e.resize((4096, 2048), Image.LANCZOS).save(os.path.join(OUT, "day_4k.jpg"), quality=88); print("day ok")
def night():
    to_equirect(mosaic("VIIRS_CityLights_2012", 4, "jpg"), 4096).convert("L").save(os.path.join(OUT, "night_4k.jpg"), quality=80); print("night ok")
if __name__ == "__main__":
    for a in sys.argv[1:] or ["day", "night", "borders"]: globals()[a]()
