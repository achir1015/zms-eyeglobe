class_name Globe
extends Node3D
## 寫實地球儀：NASA Blue Marble 日間影像＋夜間燈光、大氣光暈、國界線、圖釘、大圓航線；拉近時自動載入更清楚的衛星影像。
## 眼動操作：
##   看哪裡 → 光圈落在那裡，顯示最近的城市
##   看靠近邊緣的地方不動 → 地球自動把那裡轉到正中央（視線牽引）
##   捏合點一下／注視停留 → 選定那一點（picked）
##   捏住拖曳（滑鼠左鍵拖曳）→ 轉動地球；滾輪、搖桿、雙手捏合拉開 → 縮放

signal picked(lat: float, lon: float)
signal gaze_changed(lat: float, lon: float)

const FRONT := 1.12                    # 地球表面離眼睛的距離（公尺）
const R0 := 0.42                       # 倍率 1 的半徑（公尺）
const ZMAX := 14.0

var ball: Node3D
var area: Area3D
var lat := 23.7                        # 目前正對使用者的位置
var lon := 121.0
var zoom := 1.0
var gaze_ll = null                     # 視線落點 Vector2(緯,經) 或 null
var active := false                    # 可以操作（遊戲中）；false＝主畫面背景裝飾，自己慢慢轉
var pick_enabled := true
var show_names := true                 # 光圈旁顯示最近的城市（遊戲作答時關掉）
var remote := false                    # 同步觀看：由對方控制，不自己轉
var _shape: SphereShape3D
var _mat: ShaderMaterial
var _border: MeshInstance3D
var _ret: Node3D
var _ret_ring: MeshInstance3D
var _ret_fill: MeshInstance3D
var _lbl: Label3D
var _pins := {}
var _arc: MeshInstance3D
var _anchor := Vector3(0, 1.25, 0)
var _yaw := 0.0
var _fly := {}
var _dwell := 0.0
var _dwell_v := Vector3.ZERO
var _cool := 0.0
var _edge_t := 0.0
var _name_t := 0.0
var _still := 0.0
var _patch: MeshInstance3D
var _patch_key := ""
var _patch_gen := 0
var _pose := 0.0                       # 0 背景裝飾 → 1 遊戲位置
var _hot := PackedVector2Array()       # 注視熱點紀錄
var _hot_t := 0.0
var heat: Array = []                   # [[x,y,t]]

const SHADER := """
shader_type spatial;
render_mode unshaded, cull_back, shadows_disabled;
uniform sampler2D day : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D night : filter_linear_mipmap, repeat_enable;
uniform vec3 sun = vec3(0.0, 0.0, 1.0);
uniform float air = 1.0;
varying vec3 wn;
void vertex() { wn = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz); }
void fragment() {
	vec3 n = normalize(wn);
	vec3 v = normalize((INV_VIEW_MATRIX * vec4(VIEW, 0.0)).xyz);
	float l = dot(n, sun);
	vec3 c = texture(day, UV).rgb;
	float lit = smoothstep(-0.18, 0.85, l);
	float water = smoothstep(0.0, 0.10, c.b - max(c.r, c.g) * 0.95);
	float sp = pow(max(dot(reflect(-sun, n), v), 0.0), 42.0) * water * 0.45;
	vec3 col = pow(c, vec3(0.92)) * (0.05 + 1.55 * lit) + vec3(1.0, 0.93, 0.8) * sp;
	float ni = texture(night, UV).r;
	col += vec3(1.0, 0.78, 0.42) * ni * ni * 2.2 * (1.0 - smoothstep(-0.05, 0.3, l));
	float rim = 1.0 - max(dot(n, v), 0.0);
	col = mix(col, vec3(0.30, 0.55, 1.0) * (0.25 + 0.9 * lit), pow(rim, 3.2) * 0.7 * air);
	ALBEDO = col;
}
"""
const ATMO := """
shader_type spatial;
render_mode unshaded, blend_add, cull_back, depth_draw_never, shadows_disabled;
uniform vec3 sun = vec3(0.0, 0.0, 1.0);
varying vec3 wn;
void vertex() { wn = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz); }
void fragment() {
	vec3 n = normalize(wn);
	vec3 v = normalize((INV_VIEW_MATRIX * vec4(VIEW, 0.0)).xyz);
	float rim = 1.0 - max(dot(n, v), 0.0);
	float g = pow(rim, 2.6) * (1.0 - smoothstep(0.72, 1.0, rim));
	ALBEDO = vec3(0.28, 0.55, 1.0);
	ALPHA = clamp(g * 1.5 * (0.25 + 0.75 * smoothstep(-0.3, 0.6, dot(n, sun))), 0.0, 1.0);
}
"""
const PATCH := """
shader_type spatial;
render_mode unshaded, cull_back, depth_draw_never, shadows_disabled;
uniform sampler2D tex : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform vec3 sun = vec3(0.0, 0.0, 1.0);
uniform float fade = 0.0;
varying vec3 wn;
void vertex() { wn = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz); }
void fragment() {
	float l = smoothstep(-0.18, 0.85, dot(normalize(wn), sun));
	vec4 t = texture(tex, UV);
	ALBEDO = pow(t.rgb, vec3(0.86)) * (0.05 + 1.5 * l);
	vec2 e = smoothstep(vec2(0.0), vec2(0.16), UV) * smoothstep(vec2(0.0), vec2(0.16), vec2(1.0) - UV);
	ALPHA = e.x * e.y * fade * t.a;
}
"""


func _ready() -> void:
	ball = Node3D.new()
	add_child(ball)
	var body := MeshInstance3D.new()
	body.mesh = _sphere(144, 72)
	_mat = _shader(SHADER)
	var big := "res://assets/earth/day_8k.jpg"
	_mat.set_shader_parameter("day", load(big if ResourceLoader.exists(big) else "res://assets/earth/day_4k.jpg"))
	_mat.set_shader_parameter("night", load("res://assets/earth/night_4k.jpg"))
	body.material_override = _mat
	ball.add_child(body)
	var atmo := MeshInstance3D.new()
	atmo.mesh = body.mesh
	atmo.scale = Vector3.ONE * 1.035
	atmo.material_override = _shader(ATMO)
	atmo.name = "Atmo"
	ball.add_child(atmo)
	_build_borders()
	_patch = MeshInstance3D.new()
	_patch.material_override = _shader(PATCH)
	_patch.visible = false
	ball.add_child(_patch)
	_build_reticle()
	area = Area3D.new()
	area.collision_layer = 4
	area.collision_mask = 0
	area.monitoring = false
	var cs := CollisionShape3D.new()
	_shape = SphereShape3D.new()
	cs.shape = _shape
	area.add_child(cs)
	area.set_meta("own_dwell", true)       # 注視停留由地球自己計時（要看「同一個地點」不動才算）
	area.set_meta("on_press", func(): App.main.start_drag(null, "globe"))
	area.set_meta("on_click", func():
		if not App.main.drag_moved():
			_pick())
	add_child(area)
	_apply()


func _shader(code: String) -> ShaderMaterial:
	var s := Shader.new()
	s.code = code
	var m := ShaderMaterial.new()
	m.shader = s
	return m


static func _sphere(nx: int, ny: int) -> ArrayMesh:
	var v := PackedVector3Array()
	var uv := PackedVector2Array()
	var ix := PackedInt32Array()
	for j in ny + 1:
		var la := 90.0 - 180.0 * j / ny
		for i in nx + 1:
			v.append(Geo.vec(la, -180.0 + 360.0 * i / nx))
			uv.append(Vector2(float(i) / nx, float(j) / ny))
	for j in ny:
		for i in nx:
			var a := j * (nx + 1) + i
			ix.append_array([a, a + 1, a + nx + 1, a + 1, a + nx + 2, a + nx + 1])
	return _mesh(v, v, uv, ix)


static func _mesh(v: PackedVector3Array, n: PackedVector3Array, uv: PackedVector2Array, ix: PackedInt32Array) -> ArrayMesh:
	var a := []
	a.resize(Mesh.ARRAY_MAX)
	a[Mesh.ARRAY_VERTEX] = v
	a[Mesh.ARRAY_NORMAL] = n
	a[Mesh.ARRAY_TEX_UV] = uv
	a[Mesh.ARRAY_INDEX] = ix
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a)
	return m


func _build_borders() -> void:
	var d = JSON.parse_string(FileAccess.get_file_as_string("res://assets/earth/borders.json"))
	var v := PackedVector3Array()
	if typeof(d) == TYPE_ARRAY:
		for l in d:
			for i in range(0, l.size() - 3, 2):
				v.append(Geo.vec(l[i + 1], l[i]) * 1.0015)
				v.append(Geo.vec(l[i + 3], l[i + 2]) * 1.0015)
	var a := []
	a.resize(Mesh.ARRAY_MAX)
	a[Mesh.ARRAY_VERTEX] = v
	var m := ArrayMesh.new()
	if v.size() > 0:
		m.add_surface_from_arrays(Mesh.PRIMITIVE_LINES, a)
	_border = MeshInstance3D.new()
	_border.mesh = m
	_border.material_override = _flat(Color(1, 1, 0.85, 0.42))
	ball.add_child(_border)


static func _flat(c: Color, on_top := false) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = c
	if c.a < 1.0:
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.no_depth_test = on_top
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	return m


func set_borders(on: bool) -> void:
	_border.visible = on


func _build_reticle() -> void:
	_ret = Node3D.new()
	_ret.top_level = true
	_ret.visible = false
	add_child(_ret)
	_ret_ring = MeshInstance3D.new()
	var t := TorusMesh.new()
	t.inner_radius = 0.030
	t.outer_radius = 0.034
	t.rings = 40
	t.ring_segments = 8
	_ret_ring.mesh = t
	_ret_ring.rotation.x = PI / 2
	_ret_ring.material_override = _flat(Color(1, 1, 1, 0.95), true)
	_ret.add_child(_ret_ring)
	_ret_fill = MeshInstance3D.new()
	var t2 := TorusMesh.new()
	t2.inner_radius = 0.009
	t2.outer_radius = 0.012
	t2.rings = 24
	t2.ring_segments = 6
	_ret_fill.mesh = t2
	_ret_fill.rotation.x = PI / 2
	_ret_fill.material_override = _flat(Color(1.0, 0.75, 0.25, 0.99), true)
	_ret.add_child(_ret_fill)
	_lbl = Label3D.new()
	_lbl.font = load("res://assets/fonts/ui_font.tres")
	_lbl.font_size = 40
	_lbl.pixel_size = 0.00062
	_lbl.outline_size = 14
	_lbl.outline_modulate = Color(0, 0, 0, 0.85)
	_lbl.position = Vector3(0, 0.066, 0.01)
	_lbl.no_depth_test = true
	_lbl.render_priority = 6
	_lbl.outline_render_priority = 5
	_ret.add_child(_lbl)


## 打開地球後才會出現的東西（給 warm.gd 先編譯材質）：地圖貼片、準心、地名、標記
func warm_nodes() -> Array:
	var stem := MeshInstance3D.new()
	stem.material_override = _flat(Color.WHITE)
	stem.visible = false
	add_child(stem)
	stem.get_tree().create_timer(20.0).timeout.connect(stem.queue_free)
	return [_patch, _ret_ring, _ret_fill, _lbl, stem]


# ---------------------------------------------------------- 位置與視角
func radius() -> float:
	return R0 * zoom


## 虛擬客廳與通透模式：地球不要大到穿牆
func zoom_max() -> float:
	return 3.6 if App.main and App.main.env and App.main.env.mode in ["room", "passthrough"] else ZMAX


func recenter(head: Vector3, yaw: float) -> void:
	_anchor = head + Vector3(0, -0.04, 0)
	_yaw = yaw
	_apply()


func set_active(on: bool) -> void:
	active = on
	if on:
		_edge_t = 0.0
		_dwell = 0.0
		_cool = 1.0
	else:
		_ret.visible = false
		gaze_ll = null


func _apply() -> void:
	var r := radius()
	var side := deg_to_rad(9.0)                                   # 略偏左，右邊留給面板
	var y := _yaw + side
	var play := _anchor + Vector3(-sin(y), 0, -cos(y)) * (FRONT + r)
	var hr := 1.75                                                # 背景裝飾：放大放遠，像在太空站往外看
	var back := _anchor + Vector3(-sin(_yaw), 0, -cos(_yaw)) * 5.4 + Vector3(0, 0.25, 0)
	var k := smoothstep(0.0, 1.0, _pose)
	global_position = back.lerp(play, k)
	global_rotation = Vector3(0, y, 0)
	ball.basis = (Basis(Vector3.RIGHT, deg_to_rad(lat)) * Basis(Vector3.UP, deg_to_rad(-lon))).scaled(Vector3.ONE * lerpf(hr, r, k))
	_shape.radius = r if active else 0.01
	area.collision_layer = 4 if active and visible else 0
	var sun := (global_basis * Vector3(-0.55, 0.38, 0.74)).normalized()   # 太陽在使用者左後上方，右側邊緣是夜晚
	_mat.set_shader_parameter("sun", sun)
	_mat.set_shader_parameter("air", 1.0 / pow(zoom, 0.8))
	((ball.get_node("Atmo") as MeshInstance3D).material_override as ShaderMaterial).set_shader_parameter("sun", sun)
	(_patch.material_override as ShaderMaterial).set_shader_parameter("sun", sun)


func world_of(la: float, lo: float, lift := 1.0) -> Vector3:
	return ball.global_transform * (Geo.vec(la, lo) * lift)


func rotate_by(dlon: float, dlat: float) -> void:
	_fly = {}
	lon = Geo.wrap_lon(lon + dlon)
	lat = clampf(lat + dlat, -84.0, 84.0)
	_still = 0.0


func set_zoom(z: float) -> void:
	zoom = clampf(z, 1.0, zoom_max())
	_still = 0.0


func zoom_by(k: float) -> void:
	_fly = {}
	set_zoom(zoom * k)


## 飛到某地：先拉高再降低，像飛機航線
func fly_to(la: float, lo: float, z := -1.0, secs := 0.0) -> void:
	var a := Geo.vec(lat, lon)
	var b := Geo.vec(la, lo)
	var ang := a.angle_to(b)
	if z < 0.0:
		z = zoom
	if secs <= 0.0:
		secs = clampf(0.9 + ang * 0.9, 0.9, 3.4)
	_fly = {"a": a, "b": b, "z0": zoom, "z1": clampf(z, 1.0, zoom_max()), "t": 0.0, "d": secs, "dip": clampf(ang, 0.0, 1.0)}


func flying() -> bool:
	return not _fly.is_empty()


# ---------------------------------------------------------- 圖釘、航線
func pin(id: String, la: float, lo: float, text: String, color := Color(1, 0.35, 0.3)) -> void:
	unpin(id)
	var n := Node3D.new()
	n.set_meta("ll", Vector2(la, lo))
	n.top_level = true
	add_child(n)
	var stem := MeshInstance3D.new()
	var c := CylinderMesh.new()
	c.top_radius = 0.0018
	c.bottom_radius = 0.0008
	c.height = 0.05
	c.radial_segments = 8
	stem.mesh = c
	stem.position.y = 0.025
	stem.material_override = _flat(Color(0.95, 0.95, 0.95))
	n.add_child(stem)
	var head := MeshInstance3D.new()
	var s := SphereMesh.new()
	s.radius = 0.0085
	s.height = 0.017
	s.radial_segments = 20
	s.rings = 10
	head.mesh = s
	head.position.y = 0.054
	head.material_override = _flat(color)
	n.add_child(head)
	if text != "":
		var l := Label3D.new()
		l.font = _lbl.font
		l.text = text
		l.font_size = 38
		l.pixel_size = 0.0006
		l.outline_size = 14
		l.outline_modulate = Color(0, 0, 0, 0.85)
		l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		l.no_depth_test = true
		l.render_priority = 4
		l.outline_render_priority = 3
		l.position.y = 0.085
		n.add_child(l)
	_pins[id] = n
	_place_pins()


func unpin(id: String) -> void:
	if _pins.has(id):
		_pins[id].queue_free()
		_pins.erase(id)


func clear_pins() -> void:
	for id in _pins.keys():
		unpin(id)
	clear_arc()


func _place_pins() -> void:
	for id in _pins:
		var n: Node3D = _pins[id]
		var g: Vector2 = n.get_meta("ll")
		var p := world_of(g.x, g.y, 1.0)
		var up := (p - global_position).normalized()
		var x := up.cross(Vector3.FORWARD if absf(up.z) < 0.9 else Vector3.RIGHT).normalized()
		n.global_transform = Transform3D(Basis(x, up, x.cross(up)), p)
		n.visible = visible and active and _pose > 0.9 and up.dot((_anchor - p).normalized()) > -0.05


## 兩點之間的大圓航線（猜的位置 → 正確位置）
func arc(la1: float, lo1: float, la2: float, lo2: float, color := Color(1.0, 0.8, 0.3)) -> void:
	clear_arc()
	var a := Geo.vec(la1, lo1)
	var b := Geo.vec(la2, lo2)
	var ang := a.angle_to(b)
	if ang < 0.0005 or ang > 3.13:
		return
	var v := PackedVector3Array()
	var ix := PackedInt32Array()
	var n := 64
	var side := a.cross(b).normalized()
	for i in n + 1:
		var t := float(i) / n
		var p := a.slerp(b, t) * (1.003 + sin(t * PI) * ang * 0.10)
		var w := 0.0035
		var up := p.normalized()
		v.append_array([p + side * w, p - side * w, p + up * w, p - up * w])
		if i < n:
			var k := i * 4
			ix.append_array([k, k + 1, k + 4, k + 1, k + 5, k + 4, k + 2, k + 3, k + 6, k + 3, k + 7, k + 6])
	_arc = MeshInstance3D.new()
	_arc.mesh = _tri(v, ix)
	_arc.material_override = _flat(color)
	ball.add_child(_arc)


static func _tri(v: PackedVector3Array, ix: PackedInt32Array) -> ArrayMesh:
	var a := []
	a.resize(Mesh.ARRAY_MAX)
	a[Mesh.ARRAY_VERTEX] = v
	a[Mesh.ARRAY_INDEX] = ix
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a)
	return m


func clear_arc() -> void:
	if _arc:
		_arc.queue_free()
		_arc = null


# ---------------------------------------------------------- 每格
func _process(dt: float) -> void:
	if not visible:
		area.collision_layer = 0
		_ret.visible = false
		return
	_pose = move_toward(_pose, 1.0 if active else 0.0, dt * 1.3)
	if not active and _pose <= 0.0:
		lon = Geo.wrap_lon(lon + dt * 1.6)
	if zoom > zoom_max():
		zoom = zoom_max()
	if not _fly.is_empty():
		_fly.t += dt / float(_fly.d)
		var t := smoothstep(0.0, 1.0, clampf(_fly.t, 0.0, 1.0))
		var v: Vector3 = (_fly.a as Vector3).slerp(_fly.b, t) if (_fly.a as Vector3).angle_to(_fly.b) > 0.0001 else _fly.b
		var g := Geo.ll(v)
		lat = clampf(g.x, -84.0, 84.0)
		lon = g.y
		var z := exp(lerpf(log(_fly.z0), log(_fly.z1), t))
		zoom = maxf(1.0, z / (1.0 + sin(t * PI) * float(_fly.dip) * 1.2))
		_still = 0.0
		if _fly.t >= 1.0:
			_fly = {}
	_still += dt
	_cool = maxf(0.0, _cool - dt)
	_apply()
	if active:
		_gaze(dt)
		_place_pins()
		_update_patch(dt)
	else:
		_ret.visible = false
		for id in _pins:
			(_pins[id] as Node3D).visible = false


func _gaze(dt: float) -> void:
	var u = App.main.user
	var hit = u.pointer_hit
	var on: bool = hit != null and hit.obj == area
	if remote:
		return
	if not on:
		gaze_ll = null
		_ret.visible = false
		_dwell = 0.0
		_edge_t = 0.0
		return
	var v: Vector3 = (ball.global_transform.affine_inverse() * (hit.pos as Vector3)).normalized()
	var g := Geo.ll(v)
	gaze_ll = g
	show_reticle(g)
	gaze_changed.emit(g.x, g.y)
	_hot_t += dt
	if _hot_t > 0.12 and heat.size() < 3000:
		_hot_t = 0.0
		heat.append([snappedf((g.y + 180.0) / 360.0, 0.0001), snappedf((90.0 - g.x) / 180.0, 0.0001), snappedf(heat.size() * 0.12, 0.01)])
	# 視線牽引：看著離中心較遠的地方 0.35 秒以上，就把那裡轉過來
	var hp: Vector3 = u.head_pos()
	var ang := rad_to_deg((hit.pos - hp).angle_to(global_position - hp))            # 視線離地球中心幾度
	var lim := minf(rad_to_deg(asin(clampf(radius() / global_position.distance_to(hp), 0.0, 1.0))), 24.0) * 0.66
	var pressing: bool = u.pressing
	# 滑鼠用拖曳轉（滑鼠常常停著不動，自動轉會一直漂）；眼動、頭部、模擬眼動才用視線牽引
	if bool(App.settings.gaze_turn) and Eye.source != "mouse" and not pressing and _fly.is_empty() and ang > lim:
		_edge_t += dt
		if _edge_t > 0.35:
			var off := Vector2(Geo.wrap_lon(g.y - lon) * cos(deg_to_rad(lat)), g.x - lat).normalized()
			var sp := (10.0 + 34.0 * clampf((ang - lim) / lim, 0.0, 1.0)) / pow(zoom, 0.95) * dt
			lon = Geo.wrap_lon(lon + off.x / maxf(cos(deg_to_rad(lat)), 0.2) * sp)
			lat = clampf(lat + off.y * sp, -84.0, 84.0)
			_still = 0.0
	else:
		_edge_t = 0.0
	# 注視停留＝選定（同一個地點、角度變化小）
	if pick_enabled and u.dwell_active() and _edge_t <= 0.0 and _fly.is_empty() and _cool <= 0.0:
		if v.angle_to(_dwell_v) > deg_to_rad(4.5) / pow(zoom, 0.9):
			_dwell_v = v
			_dwell = 0.0
		else:
			_dwell_v = _dwell_v.slerp(v, clampf(dt * 2.0, 0.0, 1.0)).normalized()
			_dwell += dt
			if _dwell >= u.dwell_time() + 0.3:
				_dwell = 0.0
				_cool = 1.2
				_pick()
	else:
		_dwell = 0.0
	var k := clampf(_dwell / (u.dwell_time() + 0.3), 0.0, 1.0)
	_ret_ring.scale = Vector3.ONE * lerpf(1.0, 0.38, k)
	(_ret_ring.material_override as StandardMaterial3D).albedo_color = Color(1, 1, 1, 0.95).lerp(Color(1.0, 0.75, 0.25, 0.99), k)


func show_reticle(g: Vector2) -> void:
	var p := world_of(g.x, g.y, 1.002)
	_ret.visible = true
	_ret.global_position = p
	var hp: Vector3 = App.main.user.head_pos()
	if p.distance_to(hp) > 0.05:
		_ret.look_at(hp, Vector3.UP, true)
	_name_t -= get_process_delta_time()
	if _name_t <= 0.0:
		_name_t = 0.12
		_lbl.text = (Lookup.near_text(g.x, g.y) + "\n" if show_names else "") + Geo.ll_text(g.x, g.y)


func hide_reticle() -> void:
	_ret.visible = false


func _pick() -> void:
	if gaze_ll == null or not pick_enabled:
		return
	Snd.play("pinch", 0.6)
	picked.emit(gaze_ll.x, gaze_ll.y)


# ---------------------------------------------------------- 拉近時的高解析影像
func _update_patch(dt: float) -> void:
	var m := _patch.material_override as ShaderMaterial
	var f := float(m.get_shader_parameter("fade") if m.get_shader_parameter("fade") != null else 0.0)
	if zoom < 2.5:
		f = move_toward(f, 0.0, dt * 2.0)
		m.set_shader_parameter("fade", f)
		_patch.visible = f > 0.01
		if f <= 0.0:
			_patch_key = ""
		return
	if _patch.mesh:
		f = move_toward(f, 1.0, dt * 1.6)
		m.set_shader_parameter("fade", f)
		_patch.visible = true
	if _still < 0.45 or App.args.has("no-tiles"):
		return
	var z := clampi(int(round(log(9.0 * zoom) / log(2.0))), 5, 8)
	var c := Geo.tile(lat, lon, z)
	var x0 := int(round(c.x)) - 3
	var y0 := clampi(int(round(c.y)) - 3, 0, maxi(0, (1 << z) - 6))
	var key := "%d/%d/%d" % [z, x0, y0]
	if key == _patch_key:
		return
	_patch_key = key
	_load_patch(z, x0, y0)


func _load_patch(z: int, x0: int, y0: int) -> void:
	_patch_gen += 1
	var gen := _patch_gen
	var im := Image.create(1536, 1536, false, Image.FORMAT_RGB8)
	var got := [0, 0]
	for j in 6:
		for i in 6:
			_patch_tile(im, z, x0, y0, i, j, got)
	while got[0] < 36:
		await get_tree().process_frame
	if gen != _patch_gen or got[1] < 30:       # 已經轉到別處，或網路不通 → 不換
		if gen == _patch_gen:
			_patch_key = ""
			_still = -8.0                      # 幾秒後再試
		return
	if Tiles.web:
		im.generate_mipmaps()
	else:
		var task := WorkerThreadPool.add_task(func(): im.generate_mipmaps())
		while not WorkerThreadPool.is_task_completed(task):
			await get_tree().process_frame
		WorkerThreadPool.wait_for_task_completion(task)
	var v := PackedVector3Array()
	var uv := PackedVector2Array()
	var ix := PackedInt32Array()
	var n := 30
	for j in n + 1:
		for i in n + 1:
			var g := Geo.tile_ll(x0 + 6.0 * i / n, y0 + 6.0 * j / n, z)
			v.append(Geo.vec(g.x, g.y) * 1.0009)
			uv.append(Vector2(float(i) / n, float(j) / n))
	for j in n:
		for i in n:
			var a := j * (n + 1) + i
			ix.append_array([a, a + 1, a + n + 1, a + 1, a + n + 2, a + n + 1])
	_patch.mesh = _mesh(v, v, uv, ix)
	var m := _patch.material_override as ShaderMaterial
	m.set_shader_parameter("tex", ImageTexture.create_from_image(im))
	m.set_shader_parameter("fade", 0.0)


func _patch_tile(im: Image, z: int, x0: int, y0: int, i: int, j: int, got: Array) -> void:
	var b := await Tiles.get_tile("bm", z, x0 + i, y0 + j)
	var t: Image = await Tiles.image_bg(b, Image.FORMAT_RGB8)
	if t:
		im.blit_rect(t, Rect2i(0, 0, 256, 256), Vector2i(i * 256, j * 256))
		got[1] += 1
	got[0] += 1
