# -*- coding: utf-8 -*-
"""對照英文維基百科座標檢查題庫（地標座標、人物出生地）。"""
import json, math, urllib.parse, urllib.request, sys
from content import PLACES, PEOPLE
UA = {"User-Agent": "EyeQueryGame/1.0 (offline data checker)"}
def wiki(titles):
    out = {}
    for i in range(0, len(titles), 40):
        p = {"action": "query", "titles": "|".join(titles[i:i+40]), "prop": "coordinates", "colimit": "500", "redirects": 1, "format": "json", "formatversion": 2}
        d = json.load(urllib.request.urlopen(urllib.request.Request("https://en.wikipedia.org/w/api.php?" + urllib.parse.urlencode(p), headers=UA), timeout=30))["query"]
        m = {x["from"]: x["to"] for x in d.get("normalized", []) + d.get("redirects", [])}
        pg = {x["title"]: x for x in d["pages"]}
        for t in titles[i:i+40]:
            k = t
            while k in m: k = m[k]
            c = pg.get(k, {}).get("coordinates")
            out[t] = (c[0]["lat"], c[0]["lon"]) if c else (None if "missing" not in pg.get(k, {}) else "missing")
    return out
def km(a, b, c, d):
    a, b, c, d = map(math.radians, (a, b, c, d))
    return 6371 * 2 * math.asin(math.sqrt(math.sin((c-a)/2)**2 + math.cos(a)*math.cos(c)*math.sin((d-b)/2)**2))
bad = 0
w = wiki([p[3] for p in PLACES])
for p in PLACES:
    c = w[p[3]]
    if not isinstance(c, tuple): print("?", p[1], p[3], c); continue
    dist = km(p[4], p[5], *c)
    if dist > max(1.0, p[6] / 4000): bad += 1; print("地標", p[1], "差 %.1f km" % dist, c)
w = wiki([p[7] for p in PEOPLE])
for p in PEOPLE:
    c = w[p[7]]
    if not isinstance(c, tuple): print("?", p[1], p[7], c); continue
    dist = km(p[8], p[9], *c)
    if dist > 8: bad += 1; print("人物", p[1], p[6], "差 %.1f km" % dist, c)
t = [p[3] for p in PEOPLE]; w = wiki(t)
print("人物條目不存在：", [x for x in t if w[x] == "missing"]); print("地標", len(PLACES), "人物", len(PEOPLE), "需檢查", bad)
