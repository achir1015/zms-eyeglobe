class_name Ime
## 注音選字（眼控用）：不用打聲調，也可以只打每個字的第一個注音（例如 ㄊㄅ → 台北）。
## 詞庫：題庫地名、人名、全球城市與台灣鄉鎮；單字依常用度排序。

static var _syl := {}
static var _ph: Array = []            # [詞, [音節…], 優先度]
static var _en: Array = []


static func _load() -> void:
	if not _syl.is_empty():
		return
	var d = JSON.parse_string(FileAccess.get_file_as_string("res://assets/data/ime.json"))
	if typeof(d) != TYPE_DICTIONARY:
		return
	_syl = d.syl
	for p in d.ph:
		_ph.append([str(p[0]), Array(str(p[1]).split(" ")), float(p[2])])
	var seen := {}
	for p in Lookup.places + Lookup.people:
		if not seen.has(p.en):
			seen[p.en] = 1
			_en.append(str(p.en))
	for c in Lookup.cities:
		if not seen.has(c[1]):
			seen[c[1]] = 1
			_en.append(str(c[1]))


## 注音 → 候選 [[文字, 用掉幾個注音], …]
static func zh(buf: String, limit := 40) -> Array:
	_load()
	var out := []
	if buf == "":
		return out
	var ph := []
	for p in _ph:
		var used := _fit(buf, 0, p[1], 0)
		if used < 0:
			continue
		# 完整打完的詞優先，其次是還差幾個字的詞
		var full: int = _full(p[1])
		ph.append([float(p[2]) + (60.0 if buf.length() == full else 0.0) - used * 6.0, p[0]])
	ph.sort_custom(func(a, b): return a[0] > b[0])
	for p in ph.slice(0, 14):
		out.append([p[1], buf.length()])
	# 單字：從開頭取最長、可以成為音節的一段
	for n in range(mini(4, buf.length()), 0, -1):
		var s := buf.substr(0, n)
		if _syl.has(s):
			var chars: String = _syl[s]
			var room := limit - out.size()
			for i in mini(room, chars.length()):
				out.append([chars[i], n])
			break
	return out.slice(0, limit)


static func _full(s: Array) -> int:
	var n := 0
	for x in s:
		n += str(x).length()
	return n


## buf 從 i 起能不能對上音節 k 之後的詞；回傳還沒打到的音節數，-1＝對不上
static func _fit(buf: String, i: int, s: Array, k: int) -> int:
	if i >= buf.length():
		return s.size() - k
	if k >= s.size():
		return -1
	var y: String = s[k]
	var n := 0
	while n < y.length() and i + n < buf.length() and y[n] == buf[i + n]:
		n += 1
	var best := -1
	for m in range(n, 0, -1):
		var r := _fit(buf, i + m, s, k + 1)
		if r >= 0 and (best < 0 or r < best):
			best = r
	return best


## 英文自動完成
static func en(text: String, limit := 8) -> Array:
	_load()
	var k := Lookup.norm(text)
	var out := []
	if k.length() < 2:
		return out
	for e in _en:
		if Lookup.norm(e).begins_with(k):
			out.append([e, -1])
			if out.size() >= limit:
				break
	return out
