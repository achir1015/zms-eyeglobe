class_name Mvt
## 向量圖磚（Mapbox Vector Tile，protobuf）解碼：只解需要的圖層。可在背景執行緒執行。

## 回傳 {圖層名: {"extent": int, "features": [{"type": int, "tags": Dictionary, "geom": Array[PackedVector2Array]}]}}
static func decode(b: PackedByteArray, want: Array, max_features := 20000) -> Dictionary:
	var out := {}
	var i := 0
	var n := b.size()
	while i < n:
		var k := 0
		var s := 0
		while true:
			var c := b[i]
			i += 1
			k |= (c & 127) << s
			s += 7
			if c < 128:
				break
		if (k & 7) != 2:
			return out                          # 格式不對（例如空檔、錯誤頁）
		var ln := 0
		s = 0
		while true:
			var c := b[i]
			i += 1
			ln |= (c & 127) << s
			s += 7
			if c < 128:
				break
		if (k >> 3) == 3:
			_layer(b, i, i + ln, want, out, max_features)
		i += ln
	return out


static func _fields(b: PackedByteArray, i: int, e: int) -> Array:
	# 回傳 [欄位編號, 型別, 值或起點, 終點] 攤平
	var r := []
	while i < e:
		var k := 0
		var s := 0
		while true:
			var c := b[i]
			i += 1
			k |= (c & 127) << s
			s += 7
			if c < 128:
				break
		var t := k & 7
		if t == 0 or t == 2:
			var v := 0
			s = 0
			while true:
				var c := b[i]
				i += 1
				v |= (c & 127) << s
				s += 7
				if c < 128:
					break
			if t == 0:
				r.append_array([k >> 3, 0, v, 0])
			else:
				r.append_array([k >> 3, 2, i, i + v])
				i += v
		elif t == 5:
			r.append_array([k >> 3, 5, i, i + 4])
			i += 4
		elif t == 1:
			r.append_array([k >> 3, 1, i, i + 8])
			i += 8
		else:
			break
	return r


static func _layer(b: PackedByteArray, i0: int, e: int, want: Array, out: Dictionary, max_f: int) -> void:
	# 圖層名稱一定在最前面：先看名稱，不需要的圖層整個跳過
	if b[i0] == 0x0a:
		var ln := b[i0 + 1]
		if ln < 128 and not (b.slice(i0 + 2, i0 + 2 + ln).get_string_from_utf8() in want):
			return
	var f := _fields(b, i0, e)
	var name := ""
	var keys := []
	var vals := []
	var extent := 4096
	var feats := []
	for j in range(0, f.size(), 4):
		match int(f[j]):
			1: name = b.slice(f[j + 2], f[j + 3]).get_string_from_utf8()
			2: feats.append(j)
			3: keys.append(b.slice(f[j + 2], f[j + 3]).get_string_from_utf8())
			4: vals.append(_value(b, f[j + 2], f[j + 3]))
			5: extent = f[j + 2]
	if not (name in want):
		return
	var list := []
	for j in feats:
		if list.size() >= max_f:
			break
		var g := _fields(b, f[j + 2], f[j + 3])
		var tags := {}
		var type := 0
		var geom := []
		for q in range(0, g.size(), 4):
			match int(g[q]):
				2:
					var tg := _packed(b, g[q + 2], g[q + 3])
					for w in range(0, tg.size() - 1, 2):
						if tg[w] < keys.size() and tg[w + 1] < vals.size():
							tags[keys[tg[w]]] = vals[tg[w + 1]]
				3: type = g[q + 2]
				4: geom = _geom(_packed(b, g[q + 2], g[q + 3]))
		list.append({"type": type, "tags": tags, "geom": geom})
	out[name] = {"extent": extent, "features": list}


static func _packed(b: PackedByteArray, i: int, e: int) -> PackedInt64Array:
	var r := PackedInt64Array()
	while i < e:
		var v := 0
		var s := 0
		while true:
			var c := b[i]
			i += 1
			v |= (c & 127) << s
			s += 7
			if c < 128:
				break
		r.append(v)
	return r


static func _value(b: PackedByteArray, i: int, e: int) -> Variant:
	if i >= e:
		return null
	var f := _fields(b, i, e)
	if f.is_empty():
		return null
	match int(f[0]):
		1: return b.slice(f[2], f[3]).get_string_from_utf8()
		2: return b.decode_float(f[2])
		3: return b.decode_double(f[2])
		6: return (int(f[2]) >> 1) ^ -(int(f[2]) & 1)
		7: return int(f[2]) != 0
	return f[2]


static func _geom(g: PackedInt64Array) -> Array:
	var out := []
	var cur := PackedVector2Array()
	var x := 0
	var y := 0
	var i := 0
	var n := g.size()
	while i < n:
		var c := g[i]
		i += 1
		var op := c & 7
		if op == 7:
			continue
		for _k in c >> 3:
			if i + 1 >= n:
				break
			var a := g[i]
			var d := g[i + 1]
			i += 2
			x += (a >> 1) ^ -(a & 1)
			y += (d >> 1) ^ -(d & 1)
			if op == 1:
				if cur.size() > 0:
					out.append(cur)
				cur = PackedVector2Array()
			cur.append(Vector2(x, y))
	if cur.size() > 0:
		out.append(cur)
	return out
