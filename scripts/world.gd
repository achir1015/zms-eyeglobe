class_name World
extends Node3D
## 世界：地球儀 ↔ 立體沙盤 ↔ 置身現場 的切換，還有把目前畫面整理成「同步狀態」給其他裝置跟著看。

signal mode_changed(mode: String)

var globe: Globe
var city: City3D
var mode := "home"                     # home 主畫面背景、globe 地球、table 沙盤、fly 置身現場
var info := {}                         # 目前看的地點 {title, lat, lon, span, note}
var watching := false                  # 正在看別人的畫面（同步）
var _load_lbl: Label3D
var _load_text := ""
var _enter_t := 0.0
var _two0 := 0.0
var _two_z := 1.0
var _applied := {}


func _ready() -> void:
	globe = Globe.new()
	globe.name = "Globe"
	add_child(globe)
	city = City3D.new()
	city.name = "City"
	add_child(city)
	city.progress.connect(func(_r, t): _load_text = t)
	_load_lbl = Label3D.new()
	_load_lbl.font = load("res://assets/fonts/ui_font.tres")
	_load_lbl.font_size = 48
	_load_lbl.pixel_size = 0.0009
	_load_lbl.outline_size = 18
	_load_lbl.outline_modulate = Color(0, 0, 0, 0.85)
	_load_lbl.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_load_lbl.no_depth_test = true
	_load_lbl.render_priority = 8
	_load_lbl.outline_render_priority = 7
	add_child(_load_lbl)


func recenter(head: Vector3, yaw: float) -> void:
	globe.recenter(head, yaw)
	city.recenter(head, yaw)
	_load_lbl.global_position = head + Vector3(-sin(yaw + 0.16), -0.36, -cos(yaw + 0.16)) * 1.05


func _set_mode(m: String) -> void:
	if m == mode:
		return
	mode = m
	mode_changed.emit(m)
	print("WORLD ", m)


## 進入可操作的地球
func enter() -> void:
	recenter(App.main.user.head_pos(), App.main.user.head_yaw())
	city.close()
	Tiles.cancel_all()
	_load_text = ""
	globe.visible = true
	globe.pick_enabled = true
	globe.show_names = true
	globe.remote = watching
	globe.set_active(true)
	_enter_t = Time.get_ticks_msec() / 1000.0
	_set_mode("globe")


## 回主畫面（地球退到後面當背景）
func leave() -> void:
	city.close()
	Tiles.cancel_all()
	_load_text = ""
	watching = false
	globe.remote = false
	globe.visible = true
	globe.set_active(false)
	globe.clear_pins()
	globe.set_zoom(1.0)
	_set_mode("home")


func looking() -> bool:
	return mode in ["globe", "table", "fly"]


## 降落：下載真實地形、影像與建物，先以沙盤呈現
func land(lat: float, lon: float, span: float, title: String, person := {}) -> bool:
	info = {"title": title, "lat": lat, "lon": lon, "span": span}
	globe.fly_to(lat, lon, minf(6.0, globe.zoom_max()), 1.8)
	city.remote = watching
	city.open(lat, lon, span, title)
	var ok: bool = await city.ready_done
	if not ok:
		Snd.play("fail", 0.5)
		return false
	globe.set_active(false)
	globe.visible = false
	city.show_table()
	if not person.is_empty():
		city.show_person(person)
	Snd.play("chime", 0.7)
	_set_mode("table")
	return true


func to_globe() -> void:
	city.close()
	Tiles.cancel_all()
	_load_text = ""
	globe.visible = true
	globe.set_active(true)
	_set_mode("globe")


func to_table() -> void:
	if city.loaded:
		city.show_table()
		_set_mode("table")


func to_fly() -> void:
	if city.loaded:
		city.show_fly()
		_set_mode("fly")


func wheel(amount: float) -> void:
	if watching:
		return
	match mode:
		"globe": globe.zoom_by(1.0 + amount * 0.14)
		"table": city.size_by(1.0 + amount * 0.08)


## 捏住（或滑鼠左鍵）拖曳
func drag(kind: String, dx_deg: float, dy_deg: float) -> void:
	if watching:
		return
	if kind == "globe":
		var k := 1.0 / pow(globe.zoom, 0.92)
		globe.rotate_by(-dx_deg * 2.6 * k, -dy_deg * 2.6 * k)
	else:
		city.rotate_by(dx_deg * 3.0)


## 這段時間的注視熱點存成紀錄
func save_heat(scene: String) -> void:
	if globe.heat.size() > 20 and not watching:
		App.add_gaze(scene, Time.get_ticks_msec() / 1000.0 - _enter_t, globe.heat.size() / 4, globe.heat.duplicate(), Eye.source)
	globe.heat.clear()


func _process(dt: float) -> void:
	_load_lbl.visible = city.loading and _load_text != "" and mode != "home"
	_load_lbl.text = _load_text
	# 雙手捏合拉開／靠攏＝放大／縮小
	if mode in ["globe", "table"] and not watching:
		var d: float = App.main.user.two_pinch()
		if d > 0.02:
			if _two0 <= 0.0:
				_two0 = d
				_two_z = globe.zoom if mode == "globe" else city.table_w
			var k := pow(d / _two0, 1.4)
			if mode == "globe":
				globe.set_zoom(_two_z * k)
			else:
				city.size_by(_two_z * k / city.table_w)
		else:
			_two0 = 0.0
	if watching:
		_follow(dt)


# ---------------------------------------------------------- 同步
func state() -> Dictionary:
	var s := {"m": mode, "la": snappedf(globe.lat, 0.001), "lo": snappedf(globe.lon, 0.001), "z": snappedf(globe.zoom, 0.01)}
	if globe.gaze_ll != null and mode == "globe":
		s.g = [snappedf(globe.gaze_ll.x, 0.01), snappedf(globe.gaze_ll.y, 0.01)]
	if mode in ["table", "fly"] or city.loading:
		s.c = {"la": city.lat, "lo": city.lon, "sp": city.span, "t": city.title, "r": snappedf(city.spin, 0.1), "w": snappedf(city.table_w, 0.01)}
		if mode == "fly":
			var u = App.main.user
			var d: Vector3 = Basis(Vector3.UP, city._yaw).inverse() * u.look_dir()
			s.f = [snappedf(city.fp.x, 0.1), snappedf(city.fp.y, 0.1), snappedf(city.fp.z, 0.1), snappedf(rad_to_deg(atan2(-d.x, -d.z)), 0.1), snappedf(rad_to_deg(asin(clampf(d.y, -1.0, 1.0))), 0.1)]
	return s


func apply_state(s: Dictionary) -> void:
	_applied = s


func _follow(dt: float) -> void:
	if _applied.is_empty():
		return
	var s := _applied
	var k := clampf(dt * 5.0, 0.0, 1.0)
	var m := str(s.get("m", "globe"))
	var c = s.get("c")
	if typeof(c) == TYPE_DICTIONARY and m in ["table", "fly"]:
		if (absf(city.lat - float(c.la)) > 0.00001 or absf(city.lon - float(c.lo)) > 0.00001 or city.mode == "off") and not city.loading:
			if not _applied.has("tried") or _applied.tried != [c.la, c.lo]:
				_applied.tried = [c.la, c.lo]
				land(float(c.la), float(c.lo), float(c.sp), str(c.t))
			return
		if city.loading or not city.loaded:
			globe.hide_reticle()
			return
		if m != mode:
			if m == "fly":
				to_fly()
			else:
				to_table()
		city.spin = lerpf(city.spin, float(c.get("r", 0.0)), k)
		city.table_w = lerpf(city.table_w, float(c.get("w", 1.05)), k)
		if m == "fly" and s.has("f"):
			var f: Array = s.f
			city.fp = city.fp.lerp(Vector3(f[0], f[1], f[2]), k)
			App.main.user.follow_look(deg_to_rad(float(f[3])) + city._yaw, deg_to_rad(float(f[4])), k)
		return
	if mode in ["table", "fly"]:
		to_globe()
	globe.lat = lerpf(globe.lat, float(s.get("la", 0.0)), k)
	globe.lon = Geo.wrap_lon(globe.lon + Geo.wrap_lon(float(s.get("lo", 0.0)) - globe.lon) * k)
	globe.zoom = clampf(lerpf(globe.zoom, float(s.get("z", 1.0)), k), 1.0, globe.zoom_max())
	if s.has("g"):
		globe.show_reticle(Vector2(s.g[0], s.g[1]))
	else:
		globe.hide_reticle()
