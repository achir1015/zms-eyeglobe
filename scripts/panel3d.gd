class_name Panel3D
extends Node3D
## 空間裡的玻璃視窗：SubViewport 內放一般 Control 介面，貼在一片四邊形上（透明圓角）。
## 視線（眼動）就是游標：看到哪裡，哪裡就會有「注視回饋」；捏合手指／板機／滑鼠左鍵＝點一下。
## 視窗下方有「移動列」（捏住拖曳可搬移視窗）與「關閉」圓點，右下角有「縮放角」。

const LAYER_UI := 2

var vp: SubViewport
var ui: Control
var px := Vector2i(1280, 800)
var meters := Vector2(1.6, 1.0)
var area: Area3D
var mesh: MeshInstance3D
var overlay: Control
var cursor := Vector2(-100, -100)    # 視線／指標落點（面板像素）
var dwell := 0.0                     # 0～1 注視停留進度
var _down := false
var title := ""
var app_id := ""
var chrome: Node3D                   # 移動列、關閉鈕、縮放角
var bar: Area3D
var close_btn: Area3D
var grip: Area3D
var _mat: StandardMaterial3D
var fade := 1.0


## 建立面板：ui 是要顯示的 Control（會被撐滿），width_m 是實際寬度（公尺）
static func make(parent: Node, p_ui: Control, p_px: Vector2i, width_m: float, pos: Vector3, yaw_deg := 0.0, p_title := "", with_chrome := false) -> Panel3D:
	var p := Panel3D.new()
	p.px = p_px
	p.meters = Vector2(width_m, width_m * p_px.y / p_px.x)
	p.position = pos
	p.rotation_degrees.y = yaw_deg
	p.title = p_title
	p.name = "Panel_" + (p_title if p_title != "" else "ui")
	p._build(p_ui)
	if with_chrome:
		p._build_chrome()
	parent.add_child(p)
	return p


func _build(p_ui: Control) -> void:
	vp = SubViewport.new()
	vp.size = px
	vp.disable_3d = true
	vp.transparent_bg = true
	vp.gui_embed_subwindows = true
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(vp)
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.theme = Ui.theme()
	vp.add_child(root)
	ui = p_ui
	ui.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_child(ui)
	overlay = _Overlay.new()
	overlay.panel = self
	overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_child(overlay)

	mesh = MeshInstance3D.new()
	var q := QuadMesh.new()
	q.size = meters
	mesh.mesh = q
	_mat = StandardMaterial3D.new()
	_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_mat.blend_mode = BaseMaterial3D.BLEND_MODE_PREMULT_ALPHA   # SubViewport 透明底輸出的是預乘 alpha
	_mat.no_depth_test = false
	_mat.albedo_texture = vp.get_texture()
	_mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	_mat.render_priority = 1
	mesh.material_override = _mat
	mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mesh)

	area = Area3D.new()
	area.collision_layer = 1 << (LAYER_UI - 1)
	area.collision_mask = 0
	area.monitoring = false
	area.input_ray_pickable = false
	var cs := CollisionShape3D.new()
	var sh := BoxShape3D.new()
	sh.size = Vector3(meters.x, meters.y, 0.02)
	cs.shape = sh
	area.add_child(cs)
	area.set_meta("panel", self)
	add_child(area)


## 視窗外框：移動列（膠囊）、關閉圓點、右下縮放角
func _build_chrome() -> void:
	chrome = Node3D.new()
	add_child(chrome)
	var y := -meters.y / 2 - 0.05
	bar = _chip(Vector3(0.03, y, 0.01), Vector2(0.24, 0.035), Color(1, 1, 1, 0.55), "bar")
	bar.set_meta("on_press", func(): App.main.start_drag(self, "move"))
	close_btn = _chip(Vector3(-0.17, y, 0.01), Vector2(0.045, 0.045), Color(1, 1, 1, 0.55), "close", true)
	close_btn.set_meta("on_click", func(): App.main.close_window(self))
	var xg := Label3D.new()
	xg.text = "×"
	xg.font = load("res://assets/fonts/ui_font.tres")
	xg.font_size = 40
	xg.pixel_size = 0.0007
	xg.modulate = Color(0.1, 0.1, 0.12)
	xg.position = Vector3(0, 0, 0.004)
	xg.no_depth_test = true
	close_btn.add_child(xg)
	grip = _chip(Vector3(meters.x / 2 + 0.01, -meters.y / 2 - 0.01, 0.01), Vector2(0.06, 0.06), Color(1, 1, 1, 0.0), "grip")
	var arc := Label3D.new()
	arc.text = "◢"
	arc.font = load("res://assets/fonts/ui_font.tres")
	arc.font_size = 64
	arc.pixel_size = 0.0008
	arc.no_depth_test = true
	arc.modulate = Color(1, 1, 1, 0.5)
	grip.add_child(arc)
	var am := arc
	grip.set_meta("arc", am)
	grip.set_meta("on_press", func(): App.main.start_drag(self, "resize"))


func _chip(pos: Vector3, size: Vector2, c: Color, nm: String, round_ := false) -> Area3D:
	var a := Area3D.new()
	a.name = nm
	a.position = pos
	a.collision_layer = 4
	a.collision_mask = 0
	a.monitoring = false
	var cs := CollisionShape3D.new()
	var sh := BoxShape3D.new()
	sh.size = Vector3(size.x + 0.04, size.y + 0.04, 0.02)
	cs.shape = sh
	a.add_child(cs)
	var m := MeshInstance3D.new()
	if round_:
		var cyl := CylinderMesh.new()
		cyl.top_radius = size.x / 2
		cyl.bottom_radius = size.x / 2
		cyl.height = 0.004
		m.mesh = cyl
		m.rotation_degrees.x = 90
	else:
		var cap := CapsuleMesh.new()
		cap.radius = size.y / 2
		cap.height = maxf(size.x, size.y)
		m.mesh = cap
		m.rotation_degrees.z = 90
		m.scale = Vector3(1, 1, 0.12)
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = c
	m.material_override = mat
	if c.a > 0.0:
		a.add_child(m)
	a.set_meta("mat", mat)
	a.set_meta("base", c)
	a.set_meta("on_hover", func(on: bool):
		var mm: StandardMaterial3D = a.get_meta("mat")
		var b: Color = a.get_meta("base")
		mm.albedo_color = Color(1, 1, 1, 0.95) if on else b
		if a.has_meta("arc"):
			(a.get_meta("arc") as Label3D).modulate = Color(1, 1, 1, 0.95 if on else 0.5)
		a.scale = Vector3.ONE * (1.15 if on and App.settings.hover_fx else 1.0))
	chrome.add_child(a)
	return a


## 改變大小（縮放角）：保持像素解析度，只改實際尺寸
func set_width(w: float) -> void:
	var s := clampf(w, 0.5, 3.2) / meters.x
	scale = Vector3(s, s, 1.0)


func width_m() -> float:
	return meters.x * scale.x


## 世界座標落點 → 面板像素
func to_px(world_point: Vector3) -> Vector2:
	var l := to_local(world_point)
	return Vector2((l.x / meters.x + 0.5) * px.x, (0.5 - l.y / meters.y) * px.y)


func pointer_move(world_point: Vector3) -> void:
	cursor = to_px(world_point)
	var ev := InputEventMouseMotion.new()
	ev.position = cursor
	ev.global_position = cursor
	ev.button_mask = MOUSE_BUTTON_MASK_LEFT if _down else 0
	vp.push_input(ev, true)


func pointer_button(world_point: Vector3, pressed: bool) -> void:
	cursor = to_px(world_point)
	_down = pressed
	var ev := InputEventMouseButton.new()
	ev.position = cursor
	ev.global_position = cursor
	ev.button_index = MOUSE_BUTTON_LEFT
	ev.pressed = pressed
	ev.button_mask = MOUSE_BUTTON_MASK_LEFT if pressed else 0
	vp.push_input(ev, true)
	if pressed:
		Snd.play("click", 0.6)


## 在面板像素位置點一下（注視停留、教學示範、測試用）
func click_px(p: Vector2) -> void:
	for pressed in [true, false]:
		var ev := InputEventMouseButton.new()
		ev.position = p
		ev.global_position = p
		ev.button_index = MOUSE_BUTTON_LEFT
		ev.pressed = pressed
		vp.push_input(ev, true)
	Snd.play("click", 0.6)


func scroll(world_point: Vector3, amount: float) -> void:
	cursor = to_px(world_point)
	var ev := InputEventMouseButton.new()
	ev.position = cursor
	ev.global_position = cursor
	ev.button_index = MOUSE_BUTTON_WHEEL_UP if amount > 0 else MOUSE_BUTTON_WHEEL_DOWN
	ev.factor = absf(amount)
	ev.pressed = true
	vp.push_input(ev, true)


func pointer_leave() -> void:
	if _down:
		_down = false
		var up := InputEventMouseButton.new()
		up.position = cursor
		up.button_index = MOUSE_BUTTON_LEFT
		up.pressed = false
		vp.push_input(up, true)
	cursor = Vector2(-100, -100)
	var ev := InputEventMouseMotion.new()
	ev.position = cursor
	vp.push_input(ev, true)


## 找出面板像素位置底下可按的按鈕（注視停留用）
func button_at(p: Vector2) -> BaseButton:
	return _find_btn(_lock if _lock else ui, p)


func _find_btn(n: Node, p: Vector2) -> BaseButton:
	var kids := n.get_children()
	for i in range(kids.size() - 1, -1, -1):
		var c = kids[i]
		if c is Control and not (c as Control).is_visible_in_tree():
			continue
		var r := _find_btn(c, p)
		if r:
			return r
	if n is BaseButton and (n as BaseButton).is_visible_in_tree() and not (n as BaseButton).disabled:
		if (n as Control).get_global_rect().has_point(p):
			return n
	return null


## 依按鈕文字找按鈕並按下（教學示範與自動測試用）
func press_text(text: String) -> bool:
	var b := find_button(text)
	if b == null:
		return false
	click_px(b.get_global_rect().get_center())
	return true


func find_button(text: String) -> BaseButton:
	var exact := text.begins_with("=")
	return _find_text(ui.get_parent(), text.substr(1) if exact else text, exact)


func _find_text(n: Node, text: String, exact := false) -> BaseButton:
	if n is BaseButton and (n as BaseButton).is_visible_in_tree() and n is Button \
			and ((n as Button).text.strip_edges() == text if exact else (n as Button).text.contains(text)):
		return n
	for c in n.get_children():
		var r := _find_text(c, text, exact)
		if r:
			return r
	return null


## 面板像素 → 世界座標（教學時把聚光圈移到按鈕上）
func px_to_world(p: Vector2) -> Vector3:
	return to_global(Vector3((p.x / px.x - 0.5) * meters.x, (0.5 - p.y / px.y) * meters.y, 0.005))


func set_fade(a: float) -> void:
	fade = a
	_mat.albedo_color = Color(1, 1, 1, a)
	visible = a > 0.01


func _process(_dt: float) -> void:
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS if visible else SubViewport.UPDATE_DISABLED
	if visible:
		overlay.queue_redraw()


## 沒有權限時蓋上一層說明（擋住面板操作）；msg 空白＝解除
var _lock: PanelContainer
func set_lock(msg: String) -> void:
	if msg == "":
		if _lock:
			_lock.queue_free()
			_lock = null
		return
	if _lock == null:
		_lock = Ui.page(40, Color(0.08, 0.09, 0.1, 0.94))
		_lock.mouse_filter = Control.MOUSE_FILTER_STOP
		_lock.set_anchors_preset(Control.PRESET_FULL_RECT)
		ui.get_parent().add_child(_lock)
		ui.get_parent().move_child(_lock, overlay.get_index())
		var v := Ui.vbox(_lock, 20)
		v.alignment = BoxContainer.ALIGNMENT_CENTER
		Ui.label(v, "【鎖定】", 90, Ui.WARM).horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		var l := Ui.label(v, "", 34, Color.WHITE, true)
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		l.name = "Msg"
		Ui.button(v, "到「帳號」登入", func(): App.main.open_app("account"), 30, Ui.BLUE).size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	(_lock.find_child("Msg", true, false) as Label).text = msg


class _Overlay:
	extends Control
	var panel: Panel3D

	func _draw() -> void:
		var c: Vector2 = panel.cursor
		if c.x > -50 and (App.settings.show_gaze or not App.main or App.main.show_cursor()):
			draw_circle(c, 10.0, Color(1, 1, 1, 0.45))
			draw_arc(c, 13.0, 0, TAU, 28, Color(1, 1, 1, 0.8), 2.0)
		if panel.dwell > 0.0 and c.x > -50:
			draw_arc(c, 26.0, -PI / 2, -PI / 2 + TAU * panel.dwell, 40, Ui.TEAL, 7.0)
