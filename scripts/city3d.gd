class_name City3D
extends Node3D
## 降落場景：把地球上某個地點做成寫實 3D 實景。
##   地形＝真實高程；地表＝衛星／正射影像；建物＝OpenStreetMap 的輪廓與高度（屋頂貼空照圖、牆面有窗格）
## 兩種看法：
##   table 立體沙盤：放在使用者面前的桌面大小模型（通透模式可以放在真實房間裡）
##   fly   置身現場：一比一大小，從空中飛過，看哪裡飛哪裡

signal progress(ratio: float, text: String)
signal ready_done(ok: bool)

const TEX := 2048

var lat := 0.0
var lon := 0.0
var span := 2400.0
var title := ""
var mode := "off"                      # off／table／fly
var loading := false
var loaded := false
var remote := false
var land: Node3D                       # 單位＝公尺；x 東、y 上、z 南
var area: Area3D
var spin := 0.0                        # 沙盤旋轉（度）
var tilt := 0.0
var table_w := 1.05                    # 沙盤寬度（公尺）
var fp := Vector3.ZERO                 # 飛行：眼睛在場景裡的位置（公尺）
var going := false                     # 前進中
var lift := 0.0                        # 上升／下降（-1～1）
var stats := {}
var _n := 0                            # 地形格數
var _h := PackedFloat32Array()
var _hmin := 0.0
var _anchor := Vector3(0, 1.25, 0)
var _yaw := 0.0
var _gen := 0
var _vel := Vector3.ZERO
var _dir := Vector3.FORWARD
var _label: Label3D
var _card: Node3D
var _ring: MeshInstance3D
var _ring_busy := false
var _bal := 1.0                        # 各國航照明暗不同，自動平衡
var _ort: Array = []                   # 目前地點的航照來源
var _ground_mats: Array = []   # 用到地表影像的材質（換清楚版時一起換）
var _grow := 0.0
var _shape: BoxShape3D
var _in_env := false
var _top := 0.0
var _ptr: MeshInstance3D

const WALL := """
shader_type spatial;
render_mode cull_disabled, shadows_disabled;
uniform float gain = 1.0;
varying vec3 vc;
varying float seed;
varying vec3 vn;
void vertex() { vc = COLOR.rgb; seed = COLOR.a; vn = MODELVIEW_NORMAL_MATRIX * NORMAL; }
float h1(vec2 p) { return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453); }
void fragment() {
	// 自己決定牆面朝向：Mac 顯示驅動判斷正反面會相反，陽光就照不到
	vec3 nn = normalize(vn);
	NORMAL = dot(nn, VIEW) < 0.0 ? -nn : nn;
	vec2 g = UV / vec2(2.7 + seed * 1.4, 3.4);
	vec2 f = fract(g);
	vec2 w = fwidth(g);
	float k = clamp(1.0 - max(w.x, w.y) * 1.6, 0.0, 1.0);
	float win = step(0.16, f.x) * step(f.x, 0.84) * step(0.26, f.y) * step(f.y, 0.82);
	win = mix(0.36, win, k);
	float r = h1(floor(g) + seed * 91.0);
	vec3 glass = mix(vec3(0.10, 0.15, 0.20), vec3(0.34, 0.46, 0.58), r * 0.7);
	ALBEDO = gain * 0.64 * mix(vc * (0.90 + 0.10 * step(0.06, f.y)), glass, win * 0.8);
	ROUGHNESS = mix(0.9, 0.18, win);
	SPECULAR = mix(0.3, 0.7, win);
}
"""


func _ready() -> void:
	visible = false
	land = Node3D.new()
	add_child(land)
	area = Area3D.new()
	area.collision_layer = 0
	area.collision_mask = 0
	area.monitoring = false
	var cs := CollisionShape3D.new()
	_shape = BoxShape3D.new()
	cs.shape = _shape
	area.add_child(cs)
	area.set_meta("own_dwell", true)
	area.set_meta("on_press", func(): App.main.start_drag(null, "table"))
	area.set_meta("on_click", func(): pass)
	add_child(area)
	_label = Label3D.new()
	_label.font = load("res://assets/fonts/ui_font.tres")
	_label.font_size = 54
	_label.pixel_size = 0.0008
	_label.outline_size = 18
	_label.outline_modulate = Color(0, 0, 0, 0.85)
	_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_label.no_depth_test = true
	_label.top_level = true
	add_child(_label)
	_ptr = MeshInstance3D.new()
	var t := TorusMesh.new()
	t.inner_radius = 0.016
	t.outer_radius = 0.019
	_ptr.mesh = t
	_ptr.material_override = Globe._flat(Color(1, 1, 1, 0.9), true)
	_ptr.top_level = true
	_ptr.visible = false
	add_child(_ptr)


func recenter(head: Vector3, yaw: float) -> void:
	_anchor = head
	_yaw = yaw


# ---------------------------------------------------------- 載入
func open(p_lat: float, p_lon: float, p_span: float, p_title: String) -> void:
	close()
	_gen += 1
	var gen := _gen
	lat = p_lat
	lon = p_lon
	span = clampf(p_span, 900.0, 200000.0)
	title = p_title
	loading = true
	loaded = false
	stats = {"tiles": 0, "fail": 0, "buildings": 0}
	var t0 := Time.get_ticks_msec()
	progress.emit(0.02, "正在下載「%s」的真實地形…" % title)
	var tw := Geo.in_taiwan(lat, lon) and span < 60000.0
	var dem := await _dem(lat, lon, span, gen)
	if gen != _gen:
		return
	progress.emit(0.25, "正在下載衛星影像…")
	var vec := []
	if span <= 9000.0:
		vec = await _vectors(gen)
	if gen != _gen:
		return
	# 有官方航照的國家：直接拼高解析影像；其他地方用 10 公尺衛星影像＋描繪道路
	var img: Image = null
	var ort: Array = await Tiles.ortho(lat, lon) if span < 60000.0 else []
	if not ort.is_empty() and gen == _gen:
		img = await _mosaic(ort[0], _zoom_for(ort[1], span, 1600), lat, lon, span, gen, 0.35, 0.75)
	if img == null and gen == _gen:
		ort = []
		img = await _ground(lat, lon, span, tw, vec, TEX, gen, 0.35, 0.75)
	if gen != _gen:
		return
	_ort = ort
	if img == null and dem.is_empty():
		loading = false
		progress.emit(1.0, "下載不到這個地點的影像，請確認網路連線。")
		ready_done.emit(false)
		return
	progress.emit(0.8, "正在建立地形與建物…")
	await get_tree().process_frame
	_n = 96 if App.is_mobile() or Tiles.web else 144
	var job := {"n": _n, "span": span, "dem": dem, "vec": vec, "img": img, "t101": _t101_at(lat, lon, span), "eiffel": Geo.km(lat, lon, 48.8584, 2.2945) < 0.4, "giza": Geo.km(lat, lon, 29.9765, 31.1313) < 2.0, "max_b": 3200 if App.is_mobile() else (4000 if Tiles.web else 12000)}
	await _thread(func(): _build(job))
	if gen != _gen:
		return
	_h = job.h
	_hmin = job.hmin
	_make_nodes(job, img)
	stats.buildings = job.nb
	_top = float(job.get("ctop", 0.0))
	stats.ms = Time.get_ticks_msec() - t0
	loading = false
	loaded = true
	progress.emit(1.0, "")
	_grow = 0.0
	print("CITY ", title, " span=", int(span), " tiles=", stats.tiles, " fail=", stats.fail, " buildings=", stats.buildings, " h=", int(job.hmin), "..", int(job.hmax), " top=", int(_top), " ms=", stats.ms)
	ready_done.emit(true)
	if not ort.is_empty():
		_sharpen(ort, gen, img.get_width())


## 先看得到，再換成更清楚的：背景下載更高一級的航照，好了就換上
func _sharpen(ort: Array, gen: int, have: int) -> void:
	var small := Tiles.web
	var pack := _can_compress()
	for px in [2900, 4096 if small else 5800]:
		var z := _zoom_for(ort[1], span, px)
		if int(span / Geo.tile_m(lat, z) * 256.0) > have + 8:
			have = await _sharpen_to(ort, z, pack, gen)
		if have == 0 or gen != _gen:
			return


func _sharpen_to(ort: Array, z: int, pack: bool, gen: int) -> int:
	var t0 := Time.get_ticks_msec()
	var im := await _mosaic(ort[0], z, lat, lon, span, gen)
	if im == null or gen != _gen:
		return 0
	if pack:
		await _thread(func(): im.compress(_fmt(), Image.COMPRESS_SOURCE_SRGB))
	if gen != _gen:
		return 0
	var tex := ImageTexture.create_from_image(im)
	for m: StandardMaterial3D in _ground_mats:
		m.albedo_texture = tex
	print("SHARP ", ort[0], " z=", z, " px=", im.get_width(), " packed=", im.is_compressed(), " ms=", Time.get_ticks_msec() - t0)
	return im.get_width()


static func _balance(im: Image, most := 1.15) -> float:
	var sum := 0.0
	var w := im.get_width()
	for j in 24:
		for i in 24:
			sum += im.get_pixel(int((i + 0.5) * w / 24.0), int((j + 0.5) * w / 24.0)).srgb_to_linear().get_luminance()
	return clampf(0.115 / maxf(sum / 576.0, 0.01), 0.5, most)


static func _fmt() -> int:
	return Image.COMPRESS_ETC2 if App.is_mobile() else Image.COMPRESS_S3TC


## 這個平台能不能即時壓縮貼圖（省顯示記憶體）；線上版不行
static func _can_compress() -> bool:
	if Tiles.web or App.is_mobile() or OS.get_name() == "macOS":       # Quest 的 Godot 沒有內建 ETC2 壓縮；Mac 壓縮後地面會變黑
		return false
	var t := Image.create(16, 16, false, Image.FORMAT_RGB8)
	return t.compress(_fmt()) == OK and t.is_compressed()


## 不超過 px 像素時能用的最高層級
func _zoom_for(zmax: int, sp: float, px: int) -> int:
	var z := zmax
	while z > 5 and sp / Geo.tile_m(lat, z) * 256.0 > px:
		z -= 1
	return z


## 航照圖磚拼成剛好 sp 公尺見方的影像（全在背景執行緒，不經過顯示卡）；缺的地方用衛星影像補
func _mosaic(src: String, z: int, la: float, lo: float, sp: float, gen: int, p0 := -1.0, p1 := 0.0) -> Image:
	var c := Geo.tile(la, lo, z)
	var r := sp / Geo.tile_m(la, z) / 2.0
	var n := 1 << z
	var x0 := int(floor(c.x - r))
	var y0 := maxi(0, int(floor(c.y - r)))
	var x1 := int(floor(c.x + r))
	var y1 := mini(n - 1, int(floor(c.y + r)))
	var raw := await _batch(src, z, x0, y0, x1, y1, gen, p0, p1)
	if gen != _gen or raw.is_empty():
		return null
	var size := int(r * 2.0 * 256.0) / 4 * 4
	var ox := int((c.x - r) * 256.0)
	var oy := int((c.y - r) * 256.0)
	var res := {"im": null, "ok": 0}
	var put := func(k: Vector2i, im: Image, skip_blank: bool) -> void:
		var t := Tiles.image(raw[k])
		if t == null or (skip_blank and Tiles.blank(t)):
			return
		if t.get_format() != Image.FORMAT_RGB8:
			t.convert(Image.FORMAT_RGB8)
		im.blit_rect(t, Rect2i(0, 0, 256, 256), Vector2i(k.x * 256 - ox, k.y * 256 - oy))
		res.ok += 1
	var keys := raw.keys()
	var canvas := Image.create(size, size, false, Image.FORMAT_RGB8)
	canvas.fill(Color(0.07, 0.15, 0.2))
	var total := (x1 - x0 + 1) * (y1 - y0 + 1)
	if src != "s2":
		var bad := {"n": total - raw.size()}
		await _thread(func():
			for k in keys:
				if (raw[k] as PackedByteArray).size() < 2600 and Tiles.blank(Tiles.image(raw[k])):
					bad.n += 1)
		if bad.n > total * 0.6:
			return null
		if bad.n > 0:
			var base := await _mosaic("s2", 14, la, lo, sp, gen)
			if gen != _gen:
				return null
			if base:
				await _thread(func():
					base.clear_mipmaps()
					base.resize(size, size, Image.INTERPOLATE_BILINEAR)
					res.im = base)
				canvas = res.im
	if Tiles.web:                                      # 線上版沒有背景執行緒：分批做
		for i in keys.size():
			put.call(keys[i], canvas, src != "s2")
			if i % 6 == 5:
				await get_tree().process_frame
		canvas.generate_mipmaps()
	else:
		await _thread(func():
			for k in keys:
				put.call(k, canvas, src != "s2")
			canvas.generate_mipmaps())
	return canvas if gen == _gen and res.ok > 0 else null


func _thread(f: Callable) -> void:
	if Tiles.web:
		await get_tree().process_frame
		f.call()
		return
	var id := WorkerThreadPool.add_task(f)
	while not WorkerThreadPool.is_task_completed(id):
		await get_tree().process_frame
	WorkerThreadPool.wait_for_task_completion(id)


## 平行下載一批圖磚 → {Vector2i: bytes}
func _batch(src: String, z: int, x0: int, y0: int, x1: int, y1: int, gen: int, p0 := -1.0, p1 := 0.0) -> Dictionary:
	var out := {}
	var st := {"n": 0}
	var total := (x1 - x0 + 1) * (y1 - y0 + 1)
	for y in range(y0, y1 + 1):
		for x in range(x0, x1 + 1):
			_one(src, z, x, y, out, st)
	var last := -1
	var seen := 0
	var stall := Time.get_ticks_msec()
	while st.n < total and gen == _gen:
		if st.n != seen:
			seen = st.n
			stall = Time.get_ticks_msec()
		elif st.n > total * 0.9 and Time.get_ticks_msec() - stall > 5000:
			break                                  # 剩一兩塊很慢就不等
		if p0 >= 0.0 and st.n != last:
			last = st.n
			progress.emit(lerpf(p0, p1, float(st.n) / total), "正在下載衛星影像 %d／%d" % [st.n, total])
		await get_tree().process_frame
	return out.duplicate()


func _one(src: String, z: int, x: int, y: int, out: Dictionary, st: Dictionary) -> void:
	var b := await Tiles.get_tile(src, z, x, y)
	if b.size() > 0:
		out[Vector2i(x, y)] = b
		stats.tiles = int(stats.get("tiles", 0)) + 1
	elif src != "vec":
		stats.fail = int(stats.get("fail", 0)) + 1
	st.n += 1


## 高程圖磚拼成一張圖 → {img, z, x0, y0, cx, cy}
func _dem(la: float, lo: float, sp: float, gen: int) -> Dictionary:
	var z := clampi(int(floor(log(2.2 * Geo.CIRC * cos(deg_to_rad(la)) / sp) / log(2.0))), 0, 15)
	var c := Geo.tile(la, lo, z)
	var r := sp / Geo.tile_m(la, z) / 2.0 * 1.02
	var x0 := int(floor(c.x - r))
	var x1 := int(floor(c.x + r))
	var y0 := maxi(0, int(floor(c.y - r)))
	var y1 := mini((1 << z) - 1, int(floor(c.y + r)))
	var t := await _batch("dem", z, x0, y0, x1, y1, gen)
	if t.is_empty() or gen != _gen:
		return {}
	var im := Image.create((x1 - x0 + 1) * 256, (y1 - y0 + 1) * 256, false, Image.FORMAT_RGB8)
	im.fill(Color8(128, 0, 0))
	for k: Vector2i in t:
		var ti: Image = await Tiles.image_bg(t[k], Image.FORMAT_RGB8)
		if ti:
			im.blit_rect(ti, Rect2i(0, 0, 256, 256), Vector2i((k.x - x0) * 256, (k.y - y0) * 256))
	return {"data": im.get_data(), "w": im.get_width(), "h": im.get_height(), "ppm": 256.0 / Geo.tile_m(la, z), "cx": (c.x - x0) * 256.0, "cy": (c.y - y0) * 256.0}


func _vectors(gen: int) -> Array:
	var z := 14
	var c := Geo.tile(lat, lon, z)
	var tm := Geo.tile_m(lat, z)
	var r := span / tm / 2.0
	var x0 := int(floor(c.x - r))
	var y0 := int(floor(c.y - r))
	var t := await _batch("vec", z, x0, y0, int(floor(c.x + r)), int(floor(c.y + r)), gen)
	var out := []
	for k: Vector2i in t:
		var b: PackedByteArray = t[k]
		var res := {}
		await _thread(func(): res.d = Mvt.decode(b, ["building", "water", "waterway", "transportation"]))
		out.append({"d": res.d, "ox": (k.x - c.x) * tm, "oz": (k.y - c.y) * tm, "s": tm})
	return out


## 地表影像：在 2D 畫布上貼圖磚＋描繪道路水域，拍成一張 2048 的貼圖
func _ground(la: float, lo: float, sp: float, tw: bool, vec: Array, size: int, gen: int, p0: float, p1: float) -> Image:
	var layers := []
	var want := size / 256.0 * Geo.CIRC * cos(deg_to_rad(la)) / sp
	if tw:
		var z := clampi(int(round(log(want) / log(2.0))), 5, 19)
		var l := await _layer("tw", la, lo, sp, z, gen, p0, p1)
		if l.miss > 0:
			layers.append(await _layer("s2", la, lo, sp, clampi(int(round(log(want) / log(2.0))), 3, 14), gen))
		layers.append(l)
	else:
		layers.append(await _layer("s2", la, lo, sp, clampi(int(round(log(want) / log(2.0))), 3, 14), gen, p0, p1))
	if gen != _gen:
		return null
	var any := false
	for l in layers:
		any = any or not l.t.is_empty()
	if not any:
		return null
	var vp := SubViewport.new()
	vp.size = Vector2i(size, size)
	vp.disable_3d = true
	vp.render_target_update_mode = SubViewport.UPDATE_ONCE
	var cv := _Canvas.new()
	cv.layers = layers
	cv.vec = vec if not tw else []
	cv.sp = sp
	cv.px = size
	vp.add_child(cv)
	add_child(vp)
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	var im := vp.get_texture().get_image()
	vp.queue_free()
	if im == null or im.is_empty():
		return null
	await _thread(func():
		im.convert(Image.FORMAT_RGB8)
		im.generate_mipmaps())
	return im


func _layer(src: String, la: float, lo: float, sp: float, z: int, gen: int, p0 := -1.0, p1 := 0.0) -> Dictionary:
	var c := Geo.tile(la, lo, z)
	var tm := Geo.tile_m(la, z)
	var r := sp / tm / 2.0
	var x0 := int(floor(c.x - r))
	var y0 := maxi(0, int(floor(c.y - r)))
	var x1 := int(floor(c.x + r))
	var y1 := mini((1 << z) - 1, int(floor(c.y + r)))
	var raw := await _batch(src, z, x0, y0, x1, y1, gen, p0, p1)
	var t := []
	for v: Vector2i in raw:
		if gen != _gen:
			break
		var im: Image = await Tiles.image_bg(raw[v])      # 每格最多上傳一塊，避免頭盔掉幀
		if im:
			t.append([ImageTexture.create_from_image(im), (v.x - c.x) * tm + sp / 2.0, (v.y - c.y) * tm + sp / 2.0, tm])
	return {"t": t, "miss": (x1 - x0 + 1) * (y1 - y0 + 1) - t.size()}


class _Canvas:
	extends Node2D
	var layers: Array = []
	var vec: Array = []
	var sp := 1.0
	var px := 2048

	func _draw() -> void:
		var k := px / sp
		draw_rect(Rect2(0, 0, px, px), Color(0.07, 0.15, 0.2))
		for l in layers:
			for t in l.t:
				draw_texture_rect(t[0], Rect2(t[1] * k, t[2] * k, t[3] * k + 0.6, t[3] * k + 0.6), false, Color.WHITE)
		for v in vec:
			var o := Vector2(v.ox + sp / 2.0, v.oz + sp / 2.0) * k
			var w: Dictionary = v.d.get("water", {})
			if w.has("features"):
				var s: float = v.s / float(w.extent) * k
				for f in w.features:
					if f.type == 3:
						for ring: PackedVector2Array in f.geom:
							if ring.size() > 2 and _cw(ring):
								var tri := Geometry2D.triangulate_polygon(ring)
								if not tri.is_empty():
									draw_set_transform(o, 0.0, Vector2(s, s))
									RenderingServer.canvas_item_add_triangle_array(get_canvas_item(), tri, ring, PackedColorArray([Color(0.09, 0.2, 0.28, 0.6)]))
									draw_set_transform(Vector2.ZERO)
			var r: Dictionary = v.d.get("transportation", {})
			if r.has("features"):
				var s: float = v.s / float(r.extent) * k
				for f in r.features:
					if f.type != 2:
						continue
					var cls := str(f.tags.get("class", ""))
					var wd: float = {"motorway": 16.0, "trunk": 14.0, "primary": 12.0, "secondary": 10.0, "tertiary": 8.0, "minor": 5.5, "service": 3.0, "rail": 3.0}.get(cls, 0.0)
					if wd <= 0.0 or str(f.tags.get("brunnel", "")) == "tunnel":
						continue
					var col := Color(0.36, 0.37, 0.39, 0.72) if cls != "rail" else Color(0.3, 0.26, 0.22, 0.6)
					for ln: PackedVector2Array in f.geom:
						if ln.size() < 2:
							continue
						var p := PackedVector2Array()
						for q in ln:
							p.append(o + q * s)
						draw_polyline(p, col, maxf(1.0, wd * k), true)

	static func _cw(r: PackedVector2Array) -> bool:
		var a := 0.0
		for i in r.size():
			a += r[i].cross(r[(i + 1) % r.size()])
		return a > 0.0


# ---------------------------------------------------------- 建立網格（背景執行緒）
static func _dem_at(d: Dictionary, x: float, z: float) -> float:
	if d.is_empty():
		return 0.0
	var px := clampf(float(d.cx) + x * float(d.ppm) - 0.5, 0.0, d.w - 1.001)
	var py := clampf(float(d.cy) + z * float(d.ppm) - 0.5, 0.0, d.h - 1.001)
	var x0 := int(px)
	var y0 := int(py)
	var fx := px - x0
	var fy := py - y0
	var w: int = d.w
	var b: PackedByteArray = d.data
	var o := (y0 * w + x0) * 3
	var o2 := o + w * 3
	var a := b[o] * 256.0 + b[o + 1] + b[o + 2] / 256.0
	var c := b[o + 3] * 256.0 + b[o + 4] + b[o + 5] / 256.0
	var e := b[o2] * 256.0 + b[o2 + 1] + b[o2 + 2] / 256.0
	var f := b[o2 + 3] * 256.0 + b[o2 + 4] + b[o2 + 5] / 256.0
	return maxf(0.0, lerpf(lerpf(a, c, fx), lerpf(e, f, fx), fy) - 32768.0)


static func _grid(n: int, sp: float, dem: Dictionary) -> PackedFloat32Array:
	var h := PackedFloat32Array()
	h.resize((n + 1) * (n + 1))
	for j in n + 1:
		for i in n + 1:
			h[j * (n + 1) + i] = _dem_at(dem, (float(i) / n - 0.5) * sp, (float(j) / n - 0.5) * sp)
	return h


static func _terrain(n: int, sp: float, h: PackedFloat32Array, hmin: float) -> Array:
	var v := PackedVector3Array()
	var nn := PackedVector3Array()
	var uv := PackedVector2Array()
	var ix := PackedInt32Array()
	var c := sp / n
	for j in n + 1:
		for i in n + 1:
			var k := j * (n + 1) + i
			v.append(Vector3((float(i) / n - 0.5) * sp, h[k] - hmin, (float(j) / n - 0.5) * sp))
			var dx := h[k + (1 if i < n else 0)] - h[k - (1 if i > 0 else 0)]
			var dz := h[k + ((n + 1) if j < n else 0)] - h[k - ((n + 1) if j > 0 else 0)]
			nn.append(Vector3(-dx, 2.0 * c, -dz).normalized())
			uv.append(Vector2(float(i) / n, float(j) / n))
	for j in n:
		for i in n:
			var a := j * (n + 1) + i
			ix.append_array([a, a + 1, a + n + 1, a + 1, a + n + 2, a + n + 1])
	return [v, nn, uv, ix]


static func _build(job: Dictionary) -> void:
	var n: int = job.n
	var sp: float = job.span
	var h := _grid(n, sp, job.dem)
	var hmin := INF
	var hmax := -INF
	for x in h:
		hmin = minf(hmin, x)
		hmax = maxf(hmax, x)
	job.h = h
	job.hmin = hmin
	job.hmax = hmax
	job.terrain = _terrain(n, sp, h, hmin)
	# 沙盤側邊：像切下來的一塊土地
	var sv := PackedVector3Array()
	var sn := PackedVector3Array()
	var si := PackedInt32Array()
	var base := -sp * 0.035
	for side in 4:
		for i in n + 1:
			var gi := i if side < 2 else (0 if side == 2 else n)
			var gj := i if side >= 2 else (0 if side == 0 else n)
			var p: Vector3 = job.terrain[0][gj * (n + 1) + gi]
			var k := sv.size()
			sv.append_array([p, Vector3(p.x, base, p.z)])
			var nv: Vector3 = [Vector3(0, 0, -1), Vector3(0, 0, 1), Vector3(-1, 0, 0), Vector3(1, 0, 0)][side]
			sn.append_array([nv, nv])
			if i < n:
				si.append_array([k, k + 1, k + 2, k + 1, k + 3, k + 2])
	job.skirt = [sv, sn, si]
	_buildings(job, h, hmin)


static func _h_at(h: PackedFloat32Array, n: int, sp: float, x: float, z: float) -> float:
	var fx := clampf((x / sp + 0.5) * n, 0.0, n - 0.001)
	var fz := clampf((z / sp + 0.5) * n, 0.0, n - 0.001)
	var i := int(fx)
	var j := int(fz)
	var k := j * (n + 1) + i
	return lerpf(lerpf(h[k], h[k + 1], fx - i), lerpf(h[k + n + 1], h[k + n + 2], fx - i), fz - j)


static func _buildings(job: Dictionary, h: PackedFloat32Array, hmin: float) -> void:
	var sp: float = job.span
	var half := sp / 2.0
	var list := []
	for t in job.vec:
		var L: Dictionary = t.d.get("building", {})
		if not L.has("features"):
			continue
		var s: float = t.s / float(L.extent)
		for f in L.features:
			if f.type != 3 or f.geom.is_empty() or bool(f.tags.get("hide_3d", false)):
				continue
			var o := Vector2(t.ox, t.oz)
			var hh := float(f.tags.get("render_height", 6.0))
			for ring: PackedVector2Array in f.geom:          # 圖磚把同高度的建物合併成一筆，要逐棟拆開
				if ring.size() < 3:
					continue
				var c: Vector2 = o + ring[0] * s
				if absf(c.x) > half * 0.975 or absf(c.y) > half * 0.975:
					continue
				if job.t101 != Vector2.INF and c.distance_to(job.t101) < 55.0 and hh > 60.0:
					continue                                 # 台北 101 另外做
				if job.eiffel and c.length() < 100.0:
					continue                                 # 艾菲爾鐵塔另外做鏤空鐵架
				list.append([c.length() - hh * 6.0, f, o, s, hh, ring])
	list.sort_custom(func(a, b): return a[0] < b[0])
	if list.size() > int(job.max_b):
		list.resize(int(job.max_b))
	var wv := PackedVector3Array()
	var wn := PackedVector3Array()
	var wu := PackedVector2Array()
	var wc := PackedColorArray()
	var wi := PackedInt32Array()
	var rv := PackedVector3Array()
	var rn := PackedVector3Array()
	var ru := PackedVector2Array()
	var ri := PackedInt32Array()
	var img: Image = job.img
	var iw := img.get_width() if img else 1
	var ctop := 0.0                          # 中央地標的高度（地名要標在它上面）
	var rng := RandomNumberGenerator.new()
	var pal := [Color(0.62, 0.58, 0.51), Color(0.52, 0.51, 0.49), Color(0.58, 0.50, 0.42), Color(0.45, 0.47, 0.50), Color(0.55, 0.42, 0.34), Color(0.68, 0.66, 0.62), Color(0.60, 0.53, 0.46)]
	for it in list:
		var f: Dictionary = it[1]
		var hh: float = it[4]
		var h0 := float(f.tags.get("render_min_height", 0.0))
		var ring: PackedVector2Array = it[5]
		var p := PackedVector2Array()
		var ar := 0.0
		for q in ring:
			var w: Vector2 = it[2] + q * float(it[3])
			if p.is_empty() or p[p.size() - 1].distance_to(w) > 0.25:
				p.append(w)
		if p.size() > 2 and p[0].distance_to(p[p.size() - 1]) < 0.25:
			p.remove_at(p.size() - 1)
		if p.size() < 3:
			continue
		for i in p.size():
			ar += p[i].cross(p[(i + 1) % p.size()])
		if ar <= 0.0:
			continue                         # 中庭（內環）略過
		var g := INF
		for q in p:
			g = minf(g, _h_at(h, job.n, sp, q.x, q.y))
		g -= hmin
		var top := g + maxf(hh, 3.0)
		var bot := g + h0 - (2.0 if h0 <= 0.0 else 0.0)
		if p[0].length() < sp * 0.09:
			ctop = maxf(ctop, top)
		rng.seed = int(p[0].x * 13.0) * 7919 + int(p[0].y * 13.0)
		var col: Color = pal[rng.randi() % pal.size()]
		if img:
			var c := Vector2.ZERO
			for q in p:
				c += q
			c /= p.size()
			var roof := img.get_pixel(clampi(int((c.x / sp + 0.5) * iw), 0, iw - 1), clampi(int((c.y / sp + 0.5) * iw), 0, iw - 1))
			col = col.lerp(roof, 0.3)
		var oc := str(f.tags.get("colour", ""))
		if oc.begins_with("#") and oc.length() == 7:      # OpenStreetMap 有標顏色就用真的顏色
			col = col.lerp(Color.html(oc), 0.75)
		elif hh > 90.0:
			col = col.lerp(Color(0.30, 0.42, 0.48), 0.6)       # 高樓多半是玻璃帷幕
		col.s = minf(col.s, 0.07 if col.h > 0.64 and col.h < 0.985 else 0.26)     # 地圖上的顏色常是純色；真的牆面沒有亮紫、粉紅
		col.v = minf(col.v, 0.7)
		col.a = rng.randf()
		var apex := Vector2.INF
		if job.giza and hh > 15.0 and ar > 1500.0:           # 金字塔：往中心收成尖頂
			apex = Vector2.ZERO
			for q in p:
				apex += q
			apex /= p.size()
			col = Color(0.66, 0.55, 0.38, col.a)
		var u := 0.0
		for i in p.size():
			var a := p[i]
			var b := p[(i + 1) % p.size()]
			var d := b - a
			var len := d.length()
			var nv := Vector3(d.y, 0, -d.x) / maxf(len, 0.001)
			var k := wv.size()
			if apex != Vector2.INF:
				var sl := (Vector3(b.x - a.x, 0, b.y - a.y)).cross(Vector3(apex.x - a.x, top - bot, apex.y - a.y)).normalized() * -1.0
				rv.append_array([Vector3(a.x, bot, a.y), Vector3(b.x, bot, b.y), Vector3(apex.x, top, apex.y)])
				rn.append_array([sl, sl, sl])
				ru.append_array([Vector2(a.x / sp + 0.5, a.y / sp + 0.5), Vector2(b.x / sp + 0.5, b.y / sp + 0.5), Vector2(apex.x / sp + 0.5, apex.y / sp + 0.5)])
				ri.append_array([rv.size() - 3, rv.size() - 2, rv.size() - 1])
				continue
			wv.append_array([Vector3(a.x, bot, a.y), Vector3(b.x, bot, b.y), Vector3(b.x, top, b.y), Vector3(a.x, top, a.y)])
			wn.append_array([nv, nv, nv, nv])
			wu.append_array([Vector2(u, 0), Vector2(u + len, 0), Vector2(u + len, top - bot), Vector2(u, top - bot)])
			wc.append_array([col, col, col, col])
			wi.append_array([k, k + 1, k + 2, k, k + 2, k + 3])
			u += len
		var tri := Geometry2D.triangulate_polygon(p)
		var r0 := rv.size()
		if not tri.is_empty() and apex == Vector2.INF:
			for q in p:
				rv.append(Vector3(q.x, top, q.y))
				rn.append(Vector3.UP)
				ru.append(Vector2(q.x / sp + 0.5, q.y / sp + 0.5))
			for i in tri:
				ri.append(r0 + i)
	if job.eiffel:
		job.tower = _eiffel(_h_at(h, job.n, sp, 0.0, 0.0) - hmin)
		ctop = maxf(ctop, _h_at(h, job.n, sp, 0.0, 0.0) - hmin + 330.0)
	if job.t101 != Vector2.INF:
		var q: Vector2 = job.t101
		var gy := _h_at(h, job.n, sp, q.x, q.y) - hmin
		job.t101_mesh = _taipei101(Vector3(q.x, gy, q.y))
		if q.length() < sp * 0.09:
			ctop = maxf(ctop, gy + 508.0)
	job.nb = list.size()
	job.ctop = ctop
	job.walls = [wv, wn, wu, wc, wi]
	job.roofs = [rv, rn, ru, ri]


## 艾菲爾鐵塔：四隻內彎的腳＋交叉鐵架（高 330 公尺、底寬 125 公尺）
static func _eiffel(y0: float) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var hw := func(y: float) -> float:          # 外緣半寬
		return 5.0 + 57.5 * exp(-y / 72.0) if y < 276.0 else 5.0 * (1.0 - (y - 276.0) / 60.0)
	var lw := func(y: float) -> float:          # 每隻腳的寬度
		return lerpf(25.0, 10.0, clampf(y / 116.0, 0.0, 1.0))
	var ys := []
	var y := 0.0
	while y < 276.0:
		ys.append(y)
		y += 11.5 if y < 115.0 else 10.0
	ys.append(276.0)
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			for k in ys.size() - 1:
				var ya: float = ys[k]
				var yb: float = ys[k + 1]
				var ca := []
				var cb := []
				for c in [[0, 0], [1, 0], [1, 1], [0, 1]]:
					var oa: float = hw.call(ya)
					var ob: float = hw.call(yb)
					var ia: float = maxf(oa - float(lw.call(ya)), 0.0)
					var ib: float = maxf(ob - float(lw.call(yb)), 0.0)
					ca.append(Vector3(sx * (oa if c[0] == 0 else ia), y0 + ya, sz * (oa if c[1] == 0 else ia)))
					cb.append(Vector3(sx * (ob if c[0] == 0 else ib), y0 + yb, sz * (ob if c[1] == 0 else ib)))
				for c in 4:
					var n := (c + 1) % 4
					_strut(st, ca[c], cb[c], 1.7)
					_strut(st, ca[c], cb[n], 0.8)
					_strut(st, ca[n], cb[c], 0.8)
					_strut(st, cb[c], cb[n], 0.7)
	for f in [[57.0, 36.0, 6.0], [115.0, 21.0, 5.0], [276.0, 8.0, 5.0], [300.0, 3.0, 26.0]]:       # 三層觀景台與塔尖
		_strut(st, Vector3(0, y0 + f[0], 0), Vector3(0, y0 + f[0] + f[2], 0), f[1] * 2.0)
	_strut(st, Vector3(0, y0 + 281.0, 0), Vector3(0, y0 + 330.0, 0), 2.2)
	for k in 4:                                   # 底部拱形
		var r := Basis(Vector3.UP, k * PI / 2)
		for i in 14:
			var a0 := PI * i / 14.0
			var a1 := PI * (i + 1) / 14.0
			_strut(st, r * Vector3(cos(a0) * 37.0, y0 + 12.0 + sin(a0) * 37.0, 50.0 - sin(a0) * 15.0), r * Vector3(cos(a1) * 37.0, y0 + 12.0 + sin(a1) * 37.0, 50.0 - sin(a1) * 15.0), 2.0)
	st.generate_normals()
	return st.commit()


## 台北 101：斜收的基座、八節外擴的竹節、收頂與尖塔（高 508 公尺），四角內縮
const M_DEG := 40075016.686 / 360.0
const T101 := Vector2(25.03362, 121.56487)
const GLASS := """
shader_type spatial;
render_mode cull_disabled;
uniform float gain = 1.0;
uniform float sky = 0.0;                 // 玻璃映出的天空光（頭盔的繪圖方式背光面幾乎全黑，要自己補）
varying vec3 vn;
varying vec3 wn;
void vertex() { vn = MODELVIEW_NORMAL_MATRIX * NORMAL; wn = NORMAL; }
void fragment() {
	vec3 nn = normalize(vn);
	NORMAL = dot(nn, VIEW) < 0.0 ? -nn : nn;
	vec2 g = UV / vec2(1.5, 4.2);
	vec2 w = fwidth(g);
	vec2 f = fract(g);
	float a = smoothstep(0.0, 0.02, f.y - 0.70);
	float slab = mix(a, 0.30, clamp(w.y * 1.4, 0.0, 1.0));
	float mul = mix(step(0.90, f.x), 0.10, clamp(w.x * 1.6, 0.0, 1.0));
	vec3 glass = vec3(0.075, 0.20, 0.205);
	vec3 c = mix(glass, vec3(0.20, 0.33, 0.32), slab * 0.75);
	c = mix(c, vec3(0.34, 0.42, 0.41), mul * 0.6);
	c = mix(c, COLOR.rgb, COLOR.a);
	ALBEDO = c * gain;
	METALLIC = 0.25 * (1.0 - COLOR.a);
	ROUGHNESS = mix(0.16, 0.5, max(slab, COLOR.a));
	SPECULAR = 0.7;
	float fr = pow(1.0 - clamp(abs(dot(nn, VIEW)), 0.0, 1.0), 3.0);
	float side = 0.75 + 0.25 * normalize(wn).x;            // 各面亮度略有不同，才看得出稜角
	vec3 refl = mix(vec3(0.13, 0.24, 0.27), vec3(0.42, 0.55, 0.66), fr * 0.7) * side;
	EMISSION = mix(refl * (1.0 + slab * 0.45 + mul * 0.35), c * 0.5, COLOR.a) * sky;
}
"""


static func _ring_pts(r: float, notch: float) -> PackedVector2Array:
	var p := PackedVector2Array()
	var n := notch
	for k in 4:                                    # 每個角內縮兩階
		var b := Transform2D(k * PI / 2, Vector2.ZERO)
		for q in [Vector2(r, -r + 2 * n), Vector2(r, r - 2 * n), Vector2(r - n, r - 2 * n), Vector2(r - n, r - n), Vector2(r - 2 * n, r - n), Vector2(r - 2 * n, r)]:
			if q != Vector2(r, -r + 2 * n):
				p.append(b * q)
		p.append(b * Vector2(-r + 2 * n, r))
	return p


static func _taipei101(o: Vector3) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	# [底高, 頂高, 底半寬, 頂半寬, 角內縮, 顏色（a＝蓋過玻璃的程度）]
	var secs := [[-3.0, 113.0, 31.0, 23.0, 2.6, Color(0, 0, 0, 0)], [113.0, 118.0, 21.5, 21.5, 2.2, Color(0.30, 0.36, 0.35, 1)]]
	var y := 118.0
	for i in 8:
		secs.append([y, y + 31.6, 21.8, 26.0, 2.6, Color(0, 0, 0, 0)])
		secs.append([y + 31.6, y + 33.6, 26.6, 26.6, 2.6, Color(0.42, 0.48, 0.46, 1)])
		y += 33.6
	secs.append_array([[y, y + 18.0, 17.0, 16.0, 2.0, Color(0, 0, 0, 0)], [y + 18.0, y + 42.0, 12.0, 11.0, 1.6, Color(0, 0, 0, 0)], [y + 42.0, y + 46.0, 13.0, 13.0, 1.6, Color(0.42, 0.48, 0.46, 1)],
		[y + 46.0, y + 56.0, 6.0, 5.0, 0.8, Color(0.40, 0.45, 0.44, 1)], [y + 56.0, 508.0, 2.2, 0.5, 0.2, Color(0.55, 0.58, 0.58, 1)]])
	for s in secs:
		var a := _ring_pts(s[2], s[4])
		var b := _ring_pts(s[3], s[4])
		var col: Color = s[5]
		var n := a.size()
		var u := 0.0
		for i in n:
			var j := (i + 1) % n
			var p := [o + Vector3(a[i].x, s[0], a[i].y), o + Vector3(a[j].x, s[0], a[j].y), o + Vector3(b[j].x, s[1], b[j].y), o + Vector3(b[i].x, s[1], b[i].y)]
			var nv: Vector3 = (p[3] - p[0]).cross(p[1] - p[0]).normalized()
			var len: float = p[0].distance_to(p[1])
			var uv := [Vector2(u, s[0]), Vector2(u + len, s[0]), Vector2(u + len, s[1]), Vector2(u, s[1])]
			for k in [0, 1, 2, 0, 2, 3]:
				st.set_color(col)
				st.set_normal(nv)
				st.set_uv(uv[k])
				st.add_vertex(p[k])
			u += len
		for cap in [[a, s[0], Vector3.DOWN], [b, s[1], Vector3.UP]]:
			for i in range(n):
				for q in [Vector2.ZERO, cap[0][i], cap[0][(i + 1) % n]]:
					st.set_color(Color(0.26, 0.30, 0.30, 1))
					st.set_normal(cap[2])
					st.set_uv(Vector2.ZERO)
					st.add_vertex(o + Vector3(q.x, cap[1], q.y))
	return st.commit()


## 台灣的航照比較暗，可以多補亮一點
static func _in_taiwan(la: float, lo: float) -> bool:
	return la > 21.8 and la < 26.5 and lo > 118.1 and lo < 122.4


## 台北 101 在目前場景裡的位置（公尺）；不在範圍內回傳 Vector2.INF
static func _t101_at(la: float, lo: float, sp: float) -> Vector2:
	var p := Vector2((T101.y - lo) * M_DEG * cos(deg_to_rad(la)), (la - T101.x) * M_DEG)
	return p if maxf(absf(p.x), absf(p.y)) < sp * 0.48 and sp <= 9000.0 else Vector2.INF


static func _strut(st: SurfaceTool, a: Vector3, b: Vector3, w: float) -> void:
	var d := (b - a).normalized()
	var x := d.cross(Vector3.FORWARD if absf(d.z) < 0.9 else Vector3.RIGHT).normalized() * w * 0.5
	var z := d.cross(x).normalized() * w * 0.5
	if absf(d.y) > 0.99:
		x = Vector3(w * 0.5, 0, 0)
		z = Vector3(0, 0, w * 0.5)
	var c := [x + z, z - x, -x - z, x - z]
	for i in 4:
		var p: Vector3 = c[i]
		var q: Vector3 = c[(i + 1) % 4]
		for v in [a + p, a + q, b + q, a + p, b + q, b + p]:
			st.add_vertex(v)
	if w > 6.0:
		for v in [b + c[0], b + c[1], b + c[2], b + c[0], b + c[2], b + c[3], a + c[0], a + c[2], a + c[1], a + c[0], a + c[3], a + c[2]]:
			st.add_vertex(v)


func _make_nodes(job: Dictionary, img: Image) -> void:
	for c in land.get_children():
		c.queue_free()
	_ring = null
	var gm := StandardMaterial3D.new()
	gm.roughness = 1.0
	gm.metallic_specular = 0.08
	_ground_mats = [gm]
	gm.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	if img:
		gm.albedo_texture = ImageTexture.create_from_image(img)
		_bal = _balance(img, 1.6 if _in_taiwan(lat, lon) else 1.15)
		gm.albedo_color = Color(0.66, 0.66, 0.67) * gain() * _bal       # 影像本身已含陽光，再打光要先壓暗
	else:
		gm.albedo_color = Color(0.4, 0.45, 0.38)
	var t: Array = job.terrain
	_add(Globe._mesh(t[0], t[1], t[2], t[3]), gm)
	var s: Array = job.skirt
	var a := []
	a.resize(Mesh.ARRAY_MAX)
	a[Mesh.ARRAY_VERTEX] = s[0]
	a[Mesh.ARRAY_NORMAL] = s[1]
	a[Mesh.ARRAY_INDEX] = s[2]
	var sm := ArrayMesh.new()
	sm.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a)
	var soil := StandardMaterial3D.new()
	soil.albedo_color = Color(0.30, 0.24, 0.19)
	soil.roughness = 1.0
	soil.cull_mode = BaseMaterial3D.CULL_DISABLED
	_add(sm, soil).name = "Skirt"
	if job.has("tower"):
		var iron := StandardMaterial3D.new()
		iron.albedo_color = Color(0.36, 0.27, 0.20) * gain()
		iron.roughness = 0.75
		iron.cull_mode = BaseMaterial3D.CULL_DISABLED
		_add(job.tower, iron)
	if job.has("t101_mesh"):
		var gs := Shader.new()
		gs.code = GLASS
		var gm2 := ShaderMaterial.new()
		gm2.shader = gs
		gm2.set_shader_parameter("gain", gain() * 0.42)
		gm2.set_shader_parameter("sky", 0.12 if gain() < 1.0 else 1.0)
		_add(job.t101_mesh, gm2)
	if job.nb > 0 and (job.walls[0] as PackedVector3Array).size() > 0:
		var w: Array = job.walls
		var b := []
		b.resize(Mesh.ARRAY_MAX)
		b[Mesh.ARRAY_VERTEX] = w[0]
		b[Mesh.ARRAY_NORMAL] = w[1]
		b[Mesh.ARRAY_TEX_UV] = w[2]
		b[Mesh.ARRAY_COLOR] = w[3]
		b[Mesh.ARRAY_INDEX] = w[4]
		var wm := ArrayMesh.new()
		wm.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, b)
		var sh := Shader.new()
		sh.code = WALL
		var mat := ShaderMaterial.new()
		mat.shader = sh
		mat.set_shader_parameter("gain", gain())
		_add(wm, mat)
		var r: Array = job.roofs
		if (r[3] as PackedInt32Array).size() > 0:
			var rm := gm.duplicate() as StandardMaterial3D
			if OS.get_name() != "macOS":         # Mac 雙面材質的光照方向會相反
				rm.cull_mode = BaseMaterial3D.CULL_DISABLED
			rm.albedo_color = Color(0.70, 0.69, 0.68) * gain() * _bal
			_ground_mats.append(rm)
			_add(Globe._mesh(r[0], r[1], r[2], r[3]), rm)


func _add(m: Mesh, mat: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = m
	mi.material_override = mat
	land.add_child(mi)
	return mi


# ---------------------------------------------------------- 顯示
func show_table() -> void:
	_leave_env()
	mode = "table"
	visible = true
	spin = 0.0
	tilt = 0.0
	going = false


func show_fly() -> void:
	if not loaded:
		return
	mode = "fly"
	visible = true
	going = false
	lift = 0.0
	_vel = Vector3.ZERO
	var alt := clampf(span * 0.10, 110.0, 2600.0)
	fp = Vector3(0, 0, span * 0.30)
	fp.y = ground(fp.x, fp.z) + alt
	if not _in_env:
		_in_env = true
		App.main.env.immersive(true, true)
		if App.main.env.stars:
			App.main.env.stars.visible = false
		App.main.env.outdoor(true, 0.35 / (span * 6.0))
		App.main.env.env.ambient_light_energy = 0.42
		App.main.env.env.tonemap_exposure = 0.68 if gain() < 1.0 else 0.72
		App.main.env.env.background_energy_multiplier = 1.35
		App.main.env.sun.light_energy = 0.95
		App.main.env.sun.directional_shadow_max_distance = minf(span, 4000.0)
	App.main.user.set_far(maxf(60000.0, span * 8.0), 0.12)
	_load_ring()


func _leave_env() -> void:
	if _in_env:
		_in_env = false
		App.main.env.outdoor(false)
		App.main.env.env.background_energy_multiplier = 1.0
		App.main.env.immersive(false)
		App.main.user.set_far(400.0, 0.03)


func close() -> void:
	_gen += 1
	_leave_env()
	mode = "off"
	visible = false
	loading = false
	loaded = false
	going = false
	hide_person()
	area.collision_layer = 0
	_label.visible = false
	_ptr.visible = false
	for c in land.get_children():
		c.queue_free()
	_ring = null


## 相容渲染器（Quest、Mac、線上版）同樣的光照會比較暗 → 材質補亮
static func gain() -> float:
	if App.is_mobile() or App.args.has("as-quest"):   # --as-quest：電腦上模擬頭盔的亮度
		return 1.75                          # 頭盔裡看起來更暗，再補亮
	return 1.4 if RenderingServer.get_current_rendering_method() == "gl_compatibility" else 0.88


func ground(x: float, z: float) -> float:
	if _h.is_empty():
		return 0.0
	return _h_at(_h, _n, span, x, z) - _hmin


## 遠景：周圍更大範圍的低解析地形（飛行時才有地平線）
func _load_ring() -> void:
	if _ring or _ring_busy or App.args.has("no-ring"):
		return
	_ring_busy = true
	var gen := _gen
	var rs := minf(span * (9.0 if span < 9000.0 else 4.0), 400000.0)
	var dem := await _dem(lat, lon, rs, gen)
	var img: Image = null
	if not _ort.is_empty():
		img = await _mosaic(_ort[0], _zoom_for(_ort[1], rs, 2100), lat, lon, rs, gen)
	if img == null and gen == _gen:
		img = await _mosaic("s2", _zoom_for(14, rs, 2100), lat, lon, rs, gen)
	if gen == _gen and img:
		var job := {}
		var sp := span
		var hm := _hmin
		await _thread(func():
			var n := 96
			var h := _grid(n, rs, dem)
			for j in n + 1:
				for i in n + 1:
					var x := absf((float(i) / n - 0.5) * rs)
					var z := absf((float(j) / n - 0.5) * rs)
					h[j * (n + 1) + i] -= (sp * 0.05 + 40.0) if maxf(x, z) < sp * 0.5 else 3.0
			job.t = _terrain(n, rs, h, hm))
		if gen == _gen:
			var m := StandardMaterial3D.new()
			m.albedo_texture = ImageTexture.create_from_image(img)
			m.albedo_color = Color(0.66, 0.66, 0.67) * gain() * _balance(img)
			m.roughness = 1.0
			m.metallic_specular = 0.05
			_ring = _add(Globe._mesh(job.t[0], job.t[1], job.t[2], job.t[3]), m)
	_ring_busy = false


## 人物立牌（肖像＋姓名），站在沙盤旁邊
func show_person(p: Dictionary) -> void:
	hide_person()
	_card = Node3D.new()
	_card.top_level = true
	add_child(_card)
	var card := _card
	var bg := MeshInstance3D.new()
	var q := QuadMesh.new()
	q.size = Vector2(0.30, 0.44)
	bg.mesh = q
	bg.material_override = Globe._flat(Color(0.07, 0.10, 0.14, 0.88))
	card.add_child(bg)
	var l := Label3D.new()
	l.font = _label.font
	l.text = "%s\n%s" % [p.zh, Lookup.years(p)]
	l.font_size = 40
	l.pixel_size = 0.0007
	l.position = Vector3(0, -0.165, 0.004)
	l.render_priority = 3
	card.add_child(l)
	var t: Texture2D = await Lookup.portrait(p)
	if not is_instance_valid(card) or card != _card:
		return
	if t:
		var pm := MeshInstance3D.new()
		var pq := QuadMesh.new()
		var ar := float(t.get_width()) / t.get_height()
		var hh := 0.29
		pq.size = Vector2(minf(0.27, hh * ar), minf(hh, 0.27 / ar))
		pm.mesh = pq
		var m := Globe._flat(Color.WHITE)
		m.albedo_texture = t
		pm.material_override = m
		pm.position = Vector3(0, 0.05, 0.004)
		card.add_child(pm)


func hide_person() -> void:
	if _card:
		_card.queue_free()
		_card = null


func rotate_by(deg: float) -> void:
	spin = wrapf(spin + deg, -180.0, 180.0)


func size_by(k: float) -> void:
	table_w = clampf(table_w * k, 0.7, 2.6)


func _process(dt: float) -> void:
	if mode == "off" or not loaded:
		return
	if mode == "table":
		_grow = move_toward(_grow, 1.0, dt * 1.2)
		var s := table_w / span
		var y := _yaw + deg_to_rad(15.0)
		var c := _anchor + Vector3(-sin(y), 0, -cos(y)) * (0.66 + table_w * 0.5) + Vector3(0, -0.52, 0)
		var b := Basis(Vector3.UP, y + deg_to_rad(spin))
		var ks := smoothstep(0.0, 1.0, _grow)
		land.global_transform = Transform3D(b.scaled(Vector3(s, s * maxf(0.01, ks), s)), c)
		_shape.size = Vector3(table_w, 0.05, table_w)
		area.collision_layer = 4
		area.global_transform = Transform3D(b, c)
		_label.visible = true
		_label.text = title
		_label.global_position = c + Vector3(0, maxf(ground(0, 0), _top) * s * ks + 0.055, 0)
		if _card:
			_card.global_position = c + Basis(Vector3.UP, y) * Vector3(-table_w * 0.5 - 0.16, 0.36, 0.0)
			var hp: Vector3 = App.main.user.head_pos()
			_card.look_at(Vector3(hp.x, _card.global_position.y, hp.z), Vector3.UP, true)
		var hit = App.main.user.pointer_hit
		_ptr.visible = hit != null and hit.obj == area
		if _ptr.visible:
			_ptr.global_position = hit.pos + Vector3(0, 0.004, 0)
	else:
		area.collision_layer = 0
		_label.visible = false
		_ptr.visible = false
		if _card:
			_card.visible = false
		_fly(dt)


func _fly(dt: float) -> void:
	var u = App.main.user
	var b := Basis(Vector3.UP, _yaw)
	if not remote:
		var want := Vector3.ZERO
		var agl := maxf(fp.y - ground(fp.x, fp.z), 20.0)
		var sp := clampf(agl * 0.45, 25.0, 900.0)
		var th: float = u.throttle()
		if going or th != 0.0:
			if u.pointer_hit == null or u.pointer_hit.panel == null:
				_dir = Eye.dir                                   # 看哪裡飛哪裡（看著面板按鈕時維持原方向）
			var d := b.inverse() * _dir
			d.y = clampf(d.y, -0.6, 0.5) * 0.8
			want = d.normalized() * sp * (th if th != 0.0 else 1.0)
		want.y += (lift + u.lift()) * sp * 0.6
		_vel = _vel.lerp(want, clampf(dt * 1.5, 0.0, 1.0))
		fp += _vel * dt
		var lim := span * 0.49
		fp.x = clampf(fp.x, -lim, lim)
		fp.z = clampf(fp.z, -lim, lim)
		fp.y = clampf(fp.y, ground(fp.x, fp.z) + 30.0, ground(0, 0) + span * 1.2)
	land.global_transform = Transform3D(b, _anchor - b * fp)


## 沙盤轉動（平滑）
func turn(deg: float) -> void:
	var tw := create_tween()
	tw.tween_property(self, "spin", spin + deg, 0.6).set_trans(Tween.TRANS_SINE)


## 升高／降低一小段
func nudge(v: float) -> void:
	lift = v
	get_tree().create_timer(1.4).timeout.connect(func(): lift = 0.0)
