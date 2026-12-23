extends Node
## 查詢引擎（autoload「Lookup」）：
##   離線：題庫地標 50、歷史人物 36、全球城市與台灣鄉鎮約 940（中英文都能查）
##   線上：地址與地名用 OpenStreetMap Nominatim（每秒最多 1 次、按下查詢才送出、結果會快取）；
##         人物用維基百科＋Wikidata（只查有條目的公眾人物）
## 查詢文字只會送到上述服務，不會存到其他地方。

var places: Array = []
var people: Array = []
var cities: Array = []                 # [中文, 英文, 國家, 國家英文, 緯度, 經度, 等級]
var custom: Array = []                 # 管理伺服器上自訂的題目
var _vecs := PackedVector3Array()
var _cache := {}
var _last_nomi := 0.0


func _ready() -> void:
	places = _json("res://assets/data/places.json", [])
	people = _json("res://assets/data/people.json", [])
	cities = _json("res://assets/data/cities.json", [])
	for c in cities:
		_vecs.append(Geo.vec(c[4], c[5]))


func _json(p: String, def: Variant) -> Variant:
	var d = JSON.parse_string(FileAccess.get_file_as_string(p))
	return d if d != null else def


func all_places() -> Array:
	return places + custom


## 最近的城市 → {zh, en, country, km}
func nearest(lat: float, lon: float) -> Dictionary:
	var v := Geo.vec(lat, lon)
	var best := -2.0
	var bi := -1
	for i in _vecs.size():
		var d := v.dot(_vecs[i])
		if d > best:
			best = d
			bi = i
	if bi < 0:
		return {}
	var c: Array = cities[bi]
	return {"zh": c[0], "en": c[1], "country": c[2], "country_en": c[3], "km": Geo.EARTH_R * acos(clampf(best, -1.0, 1.0))}


func near_text(lat: float, lon: float) -> String:
	var n := nearest(lat, lon)
	if n.is_empty():
		return ""
	if n.km > 900.0:
		return "離陸地城市很遠（最近：%s %d 公里）" % [n.zh, int(n.km)]
	return "%s・%s%s" % [n.country, n.zh, "附近" if n.km < 60.0 else "　約 %d 公里" % int(n.km)]


static func norm(s: String) -> String:
	return s.strip_edges().to_lower().replace("臺", "台").replace(" ", "").replace("-", "").replace("'", "").replace(".", "").replace(",", "").replace("‧", "").replace("·", "")


## 離線查詢：回傳 [{kind, title, sub, lat, lon, span, ref}]
func local(q: String, limit := 8) -> Array:
	var k := norm(q)
	var out := []
	if k == "":
		return out
	for p in all_places():
		var s := _match(k, [p.zh, p.en])
		if s > 0:
			out.append([s + 6, {"kind": "place", "title": p.zh, "sub": p.en, "lat": p.lat, "lon": p.lon, "span": p.span, "ref": p}])
	for p in people:
		var s := _match(k, [p.zh, p.en])
		if s > 0:
			out.append([s + 5, {"kind": "person", "title": p.zh, "sub": "%s・出生於%s" % [p.job, p.place], "lat": p.lat, "lon": p.lon, "span": 3000, "ref": p}])
	for c in cities:
		var s := _match(k, [c[0], c[1]])
		if s > 0:
			out.append([s + float(c[6]), {"kind": "city", "title": c[0], "sub": "%s・%s" % [c[1], c[2]], "lat": c[4], "lon": c[5], "span": 5000, "ref": null}])
	out.sort_custom(func(a, b): return a[0] > b[0])
	return out.slice(0, limit).map(func(x): return x[1])


func _match(k: String, names: Array) -> int:
	for n in names:
		var m := norm(str(n))
		if m == k:
			return 30
	for n in names:
		var m := norm(str(n))
		if m.begins_with(k):
			return 20
		if k.length() >= 2 and m.contains(k):
			return 10
	return 0


# ---------------------------------------------------------- 線上：地址
## 地址／地名查詢（OpenStreetMap）。回傳 {ok, error, items}
func address(q: String) -> Dictionary:
	q = q.strip_edges()
	if q == "":
		return {"ok": false, "error": "請先輸入要查詢的文字", "items": []}
	if _cache.has("a:" + q):
		return _cache["a:" + q]
	var now := Time.get_ticks_msec() / 1000.0          # 服務規定：每秒最多一次
	if now - _last_nomi < 1.1:
		await get_tree().create_timer(1.1 - (now - _last_nomi)).timeout
	_last_nomi = Time.get_ticks_msec() / 1000.0
	var r = await _http("https://nominatim.openstreetmap.org/search?format=jsonv2&limit=6&accept-language=zh-TW,zh,en&q=" + q.uri_encode())
	var items := []
	if typeof(r) == TYPE_ARRAY:
		for x in r:
			items.append({"kind": "address", "title": str(x.get("name", "")) if str(x.get("name", "")) != "" else str(x.display_name).get_slice(",", 0),
				"sub": str(x.display_name), "lat": float(x.lat), "lon": float(x.lon), "span": _span_of(x), "ref": null})
	else:                                               # 主要服務沒回應 → 備用服務 Photon
		var p = await _http("https://photon.komoot.io/api/?limit=6&q=" + q.uri_encode())
		if typeof(p) != TYPE_DICTIONARY:
			return {"ok": false, "error": "地址查詢服務沒有回應，請確認網路連線；離線時仍可查內建的地標、人物與城市。", "items": []}
		for f in p.get("features", []):
			var pr: Dictionary = f.properties
			items.append({"kind": "address", "title": str(pr.get("name", pr.get("street", q))), "sub": "%s %s %s" % [pr.get("city", ""), pr.get("state", ""), pr.get("country", "")],
				"lat": float(f.geometry.coordinates[1]), "lon": float(f.geometry.coordinates[0]), "span": 2400, "ref": null})
	var out := {"ok": true, "error": "" if not items.is_empty() else "找不到「%s」。試試只輸入路名，或加上城市名稱。" % q, "items": items}
	_cache["a:" + q] = out
	return out


func _span_of(x: Dictionary) -> int:
	var bb: Array = x.get("boundingbox", [])
	if bb.size() < 4:
		return 2400
	var h := absf(float(bb[1]) - float(bb[0])) * 111320.0
	return int(clampf(h * 1.6, 1600.0, 60000.0))


# ---------------------------------------------------------- 線上：人物
## 人物查詢（維基百科→Wikidata）。回傳 {ok, error, items}；items 的 ref 與題庫人物同格式＋photo 網址
func person(q: String) -> Dictionary:
	q = q.strip_edges()
	if _cache.has("p:" + q):
		return _cache["p:" + q]
	var latin := true
	for ch in q:
		if ch.unicode_at(0) > 0x2e80:
			latin = false
	var host := "en" if latin else "zh"
	var url := "https://%s.wikipedia.org/w/api.php?action=query&generator=search&gsrsearch=%s&gsrlimit=6&prop=extracts%%7Cpageimages%%7Cpageprops&exintro=1&explaintext=1&exchars=260&exlimit=6&pithumbsize=480&ppprop=wikibase_item&redirects=1&format=json&formatversion=2&origin=*%s" % [host, q.uri_encode(), "" if latin else "&variant=zh-tw"]
	var r = await _http(url)
	if typeof(r) != TYPE_DICTIONARY:
		return {"ok": false, "error": "維基百科沒有回應，請確認網路連線。", "items": []}
	var pages: Array = r.get("query", {}).get("pages", [])
	pages.sort_custom(func(a, b): return a.get("index", 99) < b.get("index", 99))
	var ids := []
	for p in pages:
		var w := str(p.get("pageprops", {}).get("wikibase_item", ""))
		if w != "":
			ids.append(w)
	if ids.is_empty():
		return {"ok": true, "error": "維基百科找不到「%s」。" % q, "items": []}
	var ent := await _entities(ids)
	var born := {}
	for id in ent:
		var pl := _claim_id(ent[id], "P19")
		if _claim_id(ent[id], "P31") == "Q5" and pl != "":
			born[id] = pl
	var pe := await _entities(born.values()) if not born.is_empty() else {}
	var items := []
	for p in pages:
		var id := str(p.get("pageprops", {}).get("wikibase_item", ""))
		if not born.has(id) or not pe.has(born[id]):
			continue
		var e: Dictionary = ent[id]
		var b: Dictionary = pe[born[id]]
		var co = _claim(b, "P625")
		if typeof(co) != TYPE_DICTIONARY:
			continue
		var zh := _label(e, str(p.title))
		var place := _label(b, "")
		items.append({"kind": "person", "title": zh, "sub": "出生於%s" % place, "lat": float(co.latitude), "lon": float(co.longitude), "span": 3000,
			"ref": {"id": id, "zh": zh, "en": str(e.get("labels", {}).get("en", {}).get("value", "")), "wiki": str(p.title), "born": _year(e, "P569"), "died": _year(e, "P570"),
				"place": place, "job": "", "bio": str(p.get("extract", "")), "lat": float(co.latitude), "lon": float(co.longitude),
				"photo": str(p.get("thumbnail", {}).get("source", ""))}})
	var out := {"ok": true, "error": "" if not items.is_empty() else "找不到有出生地資料的人物「%s」。" % q, "items": items}
	_cache["p:" + q] = out
	return out


func _entities(ids: Array) -> Dictionary:
	var u := {}
	for i in ids:
		u[i] = 1
	var r = await _http("https://www.wikidata.org/w/api.php?action=wbgetentities&props=claims%7Clabels&languages=zh-tw%7Czh-hant%7Czh%7Cen&languagefallback=1&format=json&origin=*&ids=" + "%7C".join(PackedStringArray(u.keys())))
	return r.get("entities", {}) if typeof(r) == TYPE_DICTIONARY else {}


func _label(e: Dictionary, def: String) -> String:
	for l in ["zh-tw", "zh-hant", "zh", "en"]:
		if e.get("labels", {}).has(l):
			return str(e.labels[l].value)
	return def


func _claim(e: Dictionary, p: String) -> Variant:
	var c: Array = e.get("claims", {}).get(p, [])
	for x in c:
		if x.get("rank", "") == "preferred" and x.mainsnak.has("datavalue"):
			return x.mainsnak.datavalue.value
	for x in c:
		if x.mainsnak.has("datavalue"):
			return x.mainsnak.datavalue.value
	return null


func _claim_id(e: Dictionary, p: String) -> String:
	var v = _claim(e, p)
	return str(v.get("id", "")) if typeof(v) == TYPE_DICTIONARY else ""


func _year(e: Dictionary, p: String) -> Variant:
	var v = _claim(e, p)
	if typeof(v) != TYPE_DICTIONARY:
		return null
	var t := str(v.get("time", ""))
	return int(t.substr(1).get_slice("-", 0)) * (-1 if t.begins_with("-") else 1)


## 人物肖像（維基百科縮圖）；找不到回傳 null
func portrait(p: Dictionary) -> Texture2D:
	var key := "img:" + str(p.get("wiki", ""))
	if _cache.has(key):
		return _cache[key]
	var url := str(p.get("photo", ""))
	if url == "":
		var r = await _http("https://en.wikipedia.org/w/api.php?action=query&prop=pageimages&pithumbsize=480&redirects=1&format=json&formatversion=2&origin=*&titles=" + str(p.get("wiki", "")).uri_encode())
		if typeof(r) == TYPE_DICTIONARY:
			var pg: Array = r.get("query", {}).get("pages", [])
			if not pg.is_empty():
				url = str(pg[0].get("thumbnail", {}).get("source", ""))
	if url == "":
		return null
	var im: Image = await Tiles.image_bg(await Tiles.fetch(url, "user://tiles/p_%s.bin" % url.md5_text()))
	if im == null:
		return null
	im.generate_mipmaps()
	_cache[key] = ImageTexture.create_from_image(im)
	return _cache[key]


static func years(p: Dictionary) -> String:
	var f := func(y): return "" if y == null else ("西元前 %d" % -int(y) if int(y) < 0 else str(int(y)))
	var a: String = f.call(p.get("born"))
	var b: String = f.call(p.get("died"))
	return "%s－%s" % [a, b] if a != "" or b != "" else ""


func _http(url: String) -> Variant:
	var b := await Tiles.fetch(url)
	return JSON.parse_string(b.get_string_from_utf8()) if b.size() > 0 else null
