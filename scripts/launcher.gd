extends Node3D
## 空間主畫面：圓形 App 圖示排成弧形（每頁 4／5／4 三排），浮在使用者面前。
## 看著圖示＝圖示發亮放大（注視回饋）；捏一下＝開啟；捏住左右移動手（或滑鼠拖曳、滾輪、搖桿）＝換頁。
## 左側直立分頁列：App、環境、帳號、教學。

const APPS := [
	{"id": "tutor", "name": "使用教學", "func": "HOME"},
	{"id": "calib", "name": "眼動校正", "func": "CALIB"},
	{"id": "explore", "name": "自由探索", "func": "EXPL"},
	{"id": "search", "name": "眼動查詢", "func": "EXPL"},
	{"id": "seek", "name": "定點尋蹤", "func": "GAME"},
	{"id": "person", "name": "人物尋蹤", "func": "GAME"},
	{"id": "typing", "name": "解碼密語", "func": "GAME"},
	{"id": "sync", "name": "同步觀看", "func": "SYNC"},
	{"id": "report", "name": "我的紀錄", "func": "HOME"},
	{"id": "account", "name": "帳號", "func": ""},
	{"id": "env", "name": "環境與通透", "func": ""},
	{"id": "settings", "name": "設定", "func": ""},
	{"id": "about", "name": "關於與更新", "func": ""},
]
const PER_PAGE := 13
const R := 1.75                       # 弧形半徑（公尺）
const STEP := 12.5                    # 每欄角度
const ROW_DY := 0.27

var icons := {}                       # id -> Node3D
var pivot: Node3D
var tabs: Node3D
var dots: Array = []
var page := 0
var pages := 1
var scroll_deg := 0.0                 # 目前捲動角度
var _target_deg := 0.0
var shown := true
var _fade := 1.0


func build() -> void:
	pivot = Node3D.new()
	add_child(pivot)
	pages = int(ceil(APPS.size() / float(PER_PAGE)))
	for i in APPS.size():
		var a: Dictionary = APPS[i]
		var p := i / PER_PAGE
		var k := i % PER_PAGE
		var row := 0 if k < 4 else (1 if k < 9 else 2)
		var start: int = [0, 4, 9][row]
		var full: int = [4, 5, 4][row]
		# 這一列實際有幾個（最後一頁可能不滿）→ 依實際數量置中，左右對稱
		var cnt := mini(full, APPS.size() - p * PER_PAGE - start)
		var deg := -(float(k - start) - (cnt - 1) / 2.0) * STEP - p * STEP * 5.6
		var n := _icon(a, deg, ROW_DY * (1 - row))
		icons[a.id] = n
	# 頁面圓點
	for p in pages:
		var dmesh := Kit.sphere(self, 0.009, Vector3.ZERO, Kit.emit(Color(1, 1, 1), 1.5))
		dmesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		dots.append(dmesh)
	_place_dots()
	_build_tabs()


func _icon(a: Dictionary, deg: float, dy: float) -> Node3D:
	var n := Node3D.new()
	n.name = "Icon_" + a.id
	var rad := deg_to_rad(deg)
	n.position = Vector3(-sin(rad) * R, dy, -cos(rad) * R)
	n.rotation.y = rad
	pivot.add_child(n)
	var glow := MeshInstance3D.new()
	var gq := QuadMesh.new()
	gq.size = Vector2(0.27, 0.27)
	glow.mesh = gq
	var gm := StandardMaterial3D.new()
	gm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	gm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	gm.albedo_texture = _glow_tex()
	gm.albedo_color = Color(1, 1, 1, 0.0)
	glow.material_override = gm
	glow.position.z = -0.005
	n.add_child(glow)
	var face := MeshInstance3D.new()
	var q := QuadMesh.new()
	q.size = Vector2(0.19, 0.19)
	face.mesh = q
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
	m.alpha_scissor_threshold = 0.5
	m.albedo_texture = load("res://assets/icons/%s.png" % a.id)
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	face.material_override = m
	n.add_child(face)
	var lbl := Label3D.new()
	lbl.text = a.name
	lbl.font = load("res://assets/fonts/ui_font.tres")
	lbl.font_size = 38
	lbl.pixel_size = 0.0009
	lbl.outline_size = 24
	lbl.outline_modulate = Color(0, 0, 0, 0.9)
	lbl.position = Vector3(0, -0.13, 0.002)
	n.add_child(lbl)
	var lock := Label3D.new()
	lock.text = "鎖"
	lock.font = lbl.font
	lock.font_size = 40
	lock.pixel_size = 0.0012
	lock.position = Vector3(0.07, 0.07, 0.01)
	lock.visible = false
	lock.name = "Lock"
	n.add_child(lock)
	var area := Area3D.new()
	area.collision_layer = 4
	area.collision_mask = 0
	area.monitoring = false
	var cs := CollisionShape3D.new()
	var sh := SphereShape3D.new()
	sh.radius = 0.11
	cs.shape = sh
	area.add_child(cs)
	n.add_child(area)
	area.set_meta("app", a.id)
	area.set_meta("on_hover", func(on: bool): n.set_meta("hover", on))
	area.set_meta("on_press", func(): App.main.start_drag(null, "carousel"))
	area.set_meta("on_click", func():
		if not App.main.drag_moved():
			App.main.open_app(a.id))
	n.set_meta("glow", gm)
	n.set_meta("label", lbl)
	n.set_meta("area", area)
	return n


static var _gt: ImageTexture


static func _glow_tex() -> ImageTexture:
	if _gt:
		return _gt
	var s := 128
	var img := Image.create(s, s, false, Image.FORMAT_RGBA8)
	for y in s:
		for x in s:
			var d := Vector2(x - s / 2.0, y - s / 2.0).length() / (s / 2.0)
			var a := clampf(1.0 - d, 0.0, 1.0)
			img.set_pixel(x, y, Color(1, 1, 1, a * a * 0.9))
	_gt = ImageTexture.create_from_image(img)
	return _gt


func _build_tabs() -> void:
	tabs = Node3D.new()
	add_child(tabs)
	var deg := 3.0 * STEP
	var rad := deg_to_rad(deg)
	tabs.position = Vector3(-sin(rad) * (R - 0.05), 0.0, -cos(rad) * (R - 0.05))
	tabs.rotation.y = rad
	var bg := MeshInstance3D.new()
	var cap := CapsuleMesh.new()
	cap.radius = 0.05
	cap.height = 0.42
	bg.mesh = cap
	bg.scale = Vector3(1, 1, 0.15)
	var bm := StandardMaterial3D.new()
	bm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	bm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	bm.albedo_color = Color(0.2, 0.21, 0.23, 0.72)
	bg.material_override = bm
	tabs.add_child(bg)
	var items := [["apps", "App"], ["env", "環境"], ["user", "帳號"], ["tutor", "教學"]]
	for i in items.size():
		var it: Array = items[i]
		var y := 0.15 - i * 0.1
		var t := Node3D.new()
		t.position = Vector3(0, y, 0.012)
		tabs.add_child(t)
		var hl := MeshInstance3D.new()
		var sm := SphereMesh.new()
		sm.radius = 0.038
		sm.height = 0.076
		hl.mesh = sm
		hl.scale = Vector3(1, 1, 0.1)
		var hm := StandardMaterial3D.new()
		hm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		hm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		hm.albedo_color = Color(1, 1, 1, 0.22 if it[0] == "apps" else 0.0)
		hl.material_override = hm
		t.add_child(hl)
		var ic := MeshInstance3D.new()
		var q := QuadMesh.new()
		q.size = Vector2(0.045, 0.045)
		ic.mesh = q
		var im := StandardMaterial3D.new()
		im.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		im.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		im.albedo_texture = load("res://assets/icons/tab_%s.png" % it[0])
		ic.mesh = q
		ic.material_override = im
		ic.position.z = 0.006
		t.add_child(ic)
		var tip := Label3D.new()
		tip.text = it[1]
		tip.font = load("res://assets/fonts/ui_font.tres")
		tip.font_size = 32
		tip.pixel_size = 0.0008
		tip.position = Vector3(0.085, 0, 0.01)
		tip.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		tip.outline_size = 8
		tip.outline_modulate = Color(0, 0, 0, 0.5)
		tip.visible = false
		t.add_child(tip)
		var area := Area3D.new()
		area.collision_layer = 4
		area.monitoring = false
		var cs := CollisionShape3D.new()
		var sh := SphereShape3D.new()
		sh.radius = 0.045
		cs.shape = sh
		area.add_child(cs)
		t.add_child(area)
		area.name = "Tab_" + it[0]
		var key: String = it[0]
		area.set_meta("on_hover", func(on: bool):
			tip.visible = on
			hm.albedo_color = Color(1, 1, 1, 0.4 if on else (0.22 if key == "apps" else 0.0)))
		area.set_meta("on_click", func(): App.main.tab_click(key))


func tab_area(key: String) -> Area3D:
	return tabs.find_child("Tab_" + key, true, false) as Area3D


func _place_dots() -> void:
	for i in dots.size():
		var d: MeshInstance3D = dots[i]
		var x := (i - (dots.size() - 1) / 2.0) * 0.04
		d.position = Vector3(x, -ROW_DY - 0.22, -R + 0.02)
		d.scale = Vector3.ONE * (1.4 if i == page else 0.8)
		(d.material_override as StandardMaterial3D).albedo_color = Color(1, 1, 1, 1.0 if i == page else 0.45)


## 把主畫面放在使用者面前（head 位置、面向 yaw）
func recenter(head := Vector3.INF, yaw := 0.0) -> void:
	if head == Vector3.INF:
		head = App.main.user.head_pos()
		yaw = App.main.user.head_yaw()
	global_position = Vector3(head.x, head.y - 0.05, head.z)
	if App.main.world:
		App.main.world.recenter(head, yaw)
	rotation = Vector3(0, yaw, 0)


func scroll_by(deg: float) -> void:
	_target_deg = clampf(_target_deg + deg, 0.0, (pages - 1) * STEP * 5.6)


func snap_page() -> void:
	page = clampi(int(round(_target_deg / (STEP * 5.6))), 0, pages - 1)
	_target_deg = page * STEP * 5.6
	_place_dots()


func next_page() -> String:
	go_page(page + 1)
	return "page %d" % page


func go_page(p: int) -> void:
	page = clampi(p, 0, pages - 1)
	_target_deg = page * STEP * 5.6
	_place_dots()


func icon_pos(id: String) -> Vector3:
	return (icons[id] as Node3D).global_position if icons.has(id) else global_position


func page_of(id: String) -> int:
	for i in APPS.size():
		if APPS[i].id == id:
			return i / PER_PAGE
	return 0


func set_shown(on: bool) -> void:
	shown = on
	if on:
		visible = true
	for id in icons:
		((icons[id] as Node3D).get_meta("area") as Area3D).collision_layer = 4 if on else 0
	for c in tabs.get_children():
		var a := c.find_child("Tab_*", false, false)
		if a is Area3D:
			(a as Area3D).collision_layer = 4 if on else 0


func apply_perms() -> void:
	for a in APPS:
		var n: Node3D = icons[a.id]
		var locked := str(a.func) != "" and App.level(a.func) < 1
		(n.find_child("Lock", false, false) as Label3D).visible = locked


func _process(dt: float) -> void:
	scroll_deg = lerpf(scroll_deg, _target_deg, clampf(dt * 10.0, 0.0, 1.0))
	pivot.rotation.y = deg_to_rad(scroll_deg)
	_fade = move_toward(_fade, 1.0 if shown else 0.0, dt * 4.0)
	scale = Vector3.ONE * lerpf(0.92, 1.0, _fade)
	if _fade <= 0.001 and not shown:
		visible = false
	for id in icons:
		var n: Node3D = icons[id]
		# 不在目前頁面（轉到兩側）的圖示淡出、不能點
		var ang := absf(rad_to_deg(n.rotation.y) + scroll_deg)
		var vis := clampf((44.0 - ang) / 8.0, 0.0, 1.0)
		n.visible = vis > 0.01
		((n.get_meta("area") as Area3D)).collision_layer = 4 if shown and vis > 0.5 else 0
		var on: bool = n.get_meta("hover", false) and bool(App.settings.hover_fx) and shown
		var s := lerpf(n.scale.x, 1.14 if on else 1.0, clampf(dt * 12.0, 0.0, 1.0))
		n.scale = Vector3.ONE * maxf(s * _fade * lerpf(0.6, 1.0, vis), 0.001)
		(n.get_meta("glow") as StandardMaterial3D).albedo_color.a = lerpf((n.get_meta("glow") as StandardMaterial3D).albedo_color.a, 0.55 if on else 0.0, clampf(dt * 12.0, 0.0, 1.0))
		(n.get_meta("label") as Label3D).modulate.a = _fade * vis
		(n.get_meta("label") as Label3D).outline_modulate.a = 0.9 * _fade * vis
	tabs.scale = Vector3.ONE * maxf(_fade, 0.001)
	for d in dots:
		(d as Node3D).visible = _fade > 0.5
