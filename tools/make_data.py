# -*- coding: utf-8 -*-
"""資料檔：assets/data/places.json、people.json（題庫）、cities.json（離線地名）、ime.json（注音輸入字典）。
來源：tools/content.py（自編題庫）、Wikidata（CC0；tools/src/*.csv）、注音 pypinyin（MIT）、字頻 rime-essay（tools/src/freq.txt）。"""
import csv, json, os, re, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from content import PLACES, PEOPLE
from pypinyin import pinyin, Style, lazy_pinyin
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__))); SRC = os.path.join(ROOT, "tools", "src")
OUT = os.path.join(ROOT, "assets", "data"); os.makedirs(OUT, exist_ok=True)
TONES = "ˊˇˋ˙"
def dump(n, d):
    p = os.path.join(OUT, n); json.dump(d, open(p, "w", encoding="utf-8"), ensure_ascii=False, separators=(",", ":")); print(n, len(d), os.path.getsize(p) // 1024, "KB")
def zy(s):
    s = re.sub(r"[^\u4e00-\u9fff]", "", s)
    return [re.sub("[%s]" % TONES, "", x[0]) for x in pinyin(s.replace("臺", "台"), style=Style.BOPOMOFO)]
dump("places.json", [dict(id=p[0], zh=p[1], en=p[2], wiki=p[3], lat=p[4], lon=p[5], span=p[6], clues=p[7], fact=p[8]) for p in PLACES])
dump("people.json", [dict(id=p[0], zh=p[1], en=p[2], wiki=p[3], born=p[4], died=p[5], place=p[6], place_en=p[7], lat=p[8], lon=p[9], job=p[10], clues=p[11], bio=p[12]) for p in PEOPLE])
def rows(n): return csv.DictReader(open(os.path.join(SRC, n), encoding="utf-8"))
def pt(s):
    a = re.findall(r"-?[\d.]+(?:[eE]-?\d+)?", s); return round(float(a[1]), 3), round(float(a[0]), 3)
city = {}
FIX = {"中華民國": "台灣", "臺灣": "台灣", "中華人民共和國": "中國", "美利堅合眾國": "美國"}
fix = lambda s: FIX.get(s, s)
for r in rows("caps.csv"):
    if not r["zh"]: continue
    la, lo = pt(r["coord"]); city[r["c"]] = [r["zh"].replace("臺", "台"), r["en"], fix(r["ctry"]), r["ctryen"], la, lo, 3]
for r in rows("cities.csv"):
    if not r["zh"] or not re.search("[\u4e00-\u9fff]", r["zh"]): continue
    if r["c"] not in city:
        la, lo = pt(r["coord"]); city[r["c"]] = [r["zh"].replace("臺", "台"), r["en"], fix(r["ctry"]), r["ctryen"], la, lo, 2 if float(r["pop"] or 0) > 3e6 else 1]
tw = 0
for r in rows("tw.csv"):
    if not r["zh"] or r["c"] in city: continue
    la, lo = pt(r["coord"])
    if not (20 < la < 27 and 116 < lo < 123): continue
    city[r["c"]] = [r["zh"].replace("臺", "台"), r["en"], "台灣", "Taiwan", la, lo, 0]; tw += 1
for v in city.values():
    if v[3] in ("Taiwan", "Republic of China"): v[2], v[3] = "台灣", "Taiwan"
    if v[3] == "People's Republic of China": v[2], v[3] = "中國", "China"
C = sorted(city.values(), key=lambda v: -v[6]); dump("cities.json", C); print("台灣鄉鎮", tw)
# ---- 注音字典：音節（不含聲調）→ 常用字（依字頻）；詞庫：題庫與地名，可用聲母縮寫
freq = open(os.path.join(SRC, "freq.txt"), encoding="utf-8").read().strip()
syl = {}
for ch in freq:
    for x in pinyin(ch, style=Style.BOPOMOFO, heteronym=True)[0]:
        k = re.sub("[%s]" % TONES, "", x)
        if re.fullmatch("[\u3105-\u3129]+", k): syl.setdefault(k, [])
        else: continue
        if ch not in syl[k]: syl[k].append(ch)
seen, ph = set(), []
def add(w, pri):
    w = w.replace("臺", "台")
    if w in seen or len(re.findall("[\u4e00-\u9fff]", w)) < 2: return
    seen.add(w); ph.append([w, " ".join(zy(w)), pri])
for p in PLACES: add(p[1], 5)
for p in PEOPLE: add(p[1], 5)
for v in C: add(v[0], v[6] + 1); add(v[2], 4)
for w in "台灣 台北市 新北市 桃園市 台中市 台南市 高雄市 基隆市 新竹市 嘉義市 車站 機場 大學 醫院 公園 博物館 圖書館 夜市 老街 中正路 中山路 中華路 民生路 忠孝東路 信義路 仁愛路 和平路 復興路 建國路 國小 國中 高中 火車站 高鐵站 捷運站 市政府 區公所 郵局 百貨 海邊 瀑布 溫泉 古蹟 寺廟 教堂 城堡 美術館 動物園 海生館 燈塔 總統府 故宮博物院 阿里山 墾丁 九份 淡水 野柳 清境農場 合歡山 蘭嶼 綠島 澎湖 金門 馬祖".split(): add(w, 4)
dump("ime.json", {"syl": {k: "".join(v[:60]) for k, v in syl.items()}, "ph": ph}); print("音節", len(syl), "詞", len(ph))
