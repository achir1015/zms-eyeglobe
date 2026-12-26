extends Node3D
## 主場景：環境（透視／虛擬客廳／星空）、空間主畫面、App 視窗管理（開、關、搬移、縮放）、語音動態教學、電腦版介面、自動測試。
## 測試參數（-- 之後）：--test --open=<app> --press=<app>:<按鈕文字>;... --shot=<png> --wait=<秒> --tutor --tutor-fast
##   --pc-gaze=sim --env=room|stars --user=<帳號> --no-server --server=<網址>

const SIZES := {        # App 視窗：[像素寬, 像素高, 公尺寬]
	"calib": [1600, 1000, 1.9], "report": [1300, 1000, 1.2], "account": [1200, 1200, 1.05], "env": [1100, 1000, 0.95],
	"settings": [1300, 1150, 1.15], "about": [1100, 1000, 0.95], "tutor": [1100, 900, 0.95],
	"explore": [900, 1040, 0.62], "search": [900, 1040, 0.62], "seek": [900, 1040, 0.62], "person": [900, 1040, 0.62],
	"typing": [900, 1040, 0.62], "sync": [900, 1040, 0.62],
}
const WORLD_APPS := ["explore", "search", "seek", "person", "typing", "sync"]     # 會用到地球的 App：面板放右邊，地球在正前方

var env: Node3D
var user: Node3D
var launcher: Node3D
var world: World
var keys: Panel3D                 # 眼控鍵盤（輸入時才出現）
var windows: Array = []           # 開著的 Panel3D（最新在後）
var hud: CanvasLayer
var _sub: PanelContainer
var _sub_lbl: Label
var _status: Label
var _sub3d: Label3D
var _spot: Node3D                 # 教學聚光圈
var _drag := {}
var tutor_on := false
var _tutor_skip := false


func _ready() -> void:
	get_tree().auto_accept_quit = not DIRECT_EXIT                 # 關視窗時先走 bye()
	App.main = self
	if OS.get_name() == "Android":
		OS.request_permissions()          # Quest Pro：眼動追蹤、臉部追蹤權限（第一次會詢問）
	var xri := XRServer.find_interface("OpenXR")
	App.xr = xri != null and xri.is_initialized() and not App.args.has("no-xr")
	if App.xr:
		get_viewport().use_xr = true
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
		if App.is_mobile():
			get_viewport().msaa_3d = Viewport.MSAA_DISABLED   # Quest：MSAA＋注視點渲染會讓顯示晶片逾時
	App.phone = not App.xr and App.is_mobile()
	if App.phone:
		get_window().content_scale_factor = 1.2        # 手機螢幕小：畫面上的按鈕、字幕放大
		App.settings.pc_gaze = "mouse"                 # 手機沒有滑鼠／眼動儀：手指就是眼睛
	env = preload("res://scripts/env.gd").new()
	env.name = "Env"
	add_child(env)
	user = preload("res://scripts/user.gd").new()
	user.name = "User"
	add_child(user)
	user.setup(App.xr)
	user.home_requested.connect(func():
		if tutor_on:                               # 頭盔：教學中按 B／Y／選單鍵＝跳過教學
			stop_tutorial()
		go_home())
	env.apply(str(App.settings.env))
	world = World.new()
	world.name = "World"
	add_child(world)
	launcher = preload("res://scripts/launcher.gd").new()
	launcher.name = "Launcher"
	add_child(launcher)
	launcher.build()
	_build_pause_btn()
	_build_spot()
	if App.xr:
		_build_xr_subtitles()
	else:
		_build_hud()
	App.user_changed.connect(_on_user_changed)
	Snd.line_started.connect(func(_id, text): _show_sub(text))
	Snd.line_finished.connect(func(_id): _show_sub(""))
	_on_user_changed()
	_recenter.call_deferred()
	if not App.xr and Warm.needed():
		_warm_up()
	if not App.test_mode:
		Updater.check.call_deferred()
		if not App.settings.tutorial_done:
			_first_run.call_deferred()
	_run_test.call_deferred()


## Mac：把第一次顯示的停頓分散開（見 warm.gd），連同打開地球時才出現的視窗、準心、地圖貼片
func _warm_up() -> void:
	var w := Warm.new()
	w.name = "Warm"
	add_child(w)
	var p := Panel3D.make(self, Control.new(), Vector2i(16, 16), 0.1, Vector3.ZERO, 0.0, "", true)
	p.visible = false
	for a in p.find_children("*", "Area3D", true, false):
		a.collision_layer = 0
	var extra: Array = p.find_children("*", "GeometryInstance3D", true, false)
	extra.append_array(world.globe.warm_nodes())
	await w.run(self, hud, extra)
	p.queue_free()


func _recenter() -> void:
	await get_tree().process_frame
	await get_tree().process_frame
	launcher.recenter(user.head_pos(), user.head_yaw())


func _on_user_changed() -> void:
	launcher.apply_perms()
	env.apply(str(App.settings.env))
	_refresh_pause()
	refresh_pt_btn()
	for w in windows:
		_apply_lock(w)
		if w.ui.has_method("refresh_perms"):        # 權限變了：開著的設定頁立刻更新
			w.ui.refresh_perms()


func _apply_lock(w: Panel3D) -> void:
	var f := _func_of(w.app_id)
	if f != "" and App.level(f) < 1:
		w.set_lock("「%s」需要「%s」權限。\n目前使用者：%s（%s）" % [w.title, App.FUNC_NAMES.get(f, f), App.user_name(), App.role_name()])
	else:
		w.set_lock("")


func _func_of(id: String) -> String:
	for a in launcher.APPS:
		if a.id == id:
			return str(a.func)
	return ""


func _name_of(id: String) -> String:
	for a in launcher.APPS:
		if a.id == id:
			return str(a.name)
	return id


# ================= 視窗 =================

func open_app(id: String) -> Panel3D:
	for w in windows:
		if w.app_id == id:
			_place_front(w)
			windows.erase(w)
			windows.append(w)
			return w
	if not ResourceLoader.exists("res://scripts/apps/%s.gd" % id):
		return null
	if id in WORLD_APPS or (not windows.is_empty() and windows[0].app_id in WORLD_APPS):
		for o in windows.duplicate():                 # 用到地球的 App 一次只開一個
			if o.ui.has_method("on_close"):
				o.ui.on_close()
			o.queue_free()
		windows.clear()
		if not id in WORLD_APPS:
			world.leave()
	var ui: Control = load("res://scripts/apps/%s.gd" % id).new()
	var sz: Array = SIZES.get(id, [1200, 900, 1.1])
	var w := Panel3D.make(self, ui, Vector2i(sz[0], sz[1]), sz[2], Vector3.ZERO, 0.0, _name_of(id), true)
	w.app_id = id
	if _windows_hidden:
		set_windows_hidden(false)
	_place_front(w)
	windows.append(w)
	while windows.size() > 3:
		close_window(windows[0])
	_apply_lock(w)
	launcher.set_shown(false)
	Snd.play("chime", 0.5)
	if ui.has_method("on_open") and _func_ok(id):
		ui.on_open()
	_keep_above_floor(w)
	if App.phone:                                   # 手機：視窗拉近一點，鏡頭自動轉去看它（手機視角較窄）
		w.global_position = user.head_pos().lerp(w.global_position, 0.75)
		face_head(w)
		user.look_at_point(w.global_position + w.global_transform.basis.y * w.meters.y * 0.2)
	# 每個 App 第一次開啟：真人語音簡介
	if not tutor_on and not App.test_mode and not App.settings.app_intro.get(id, false) and Snd.text_of("a_" + id) != "":
		App.settings.app_intro[id] = true
		App.save()
		Snd.say("a_" + id)
	print("OPEN ", id)
	return w


func _func_ok(id: String) -> bool:
	var f := _func_of(id)
	return f == "" or App.level(f) >= 1


func _place_front(w: Panel3D) -> void:
	var hp: Vector3 = user.head_pos()
	var yaw: float = user.head_yaw()
	if w.app_id in WORLD_APPS:
		yaw -= deg_to_rad(31.0)
		w.global_position = hp + Vector3(-sin(yaw), -0.05, -cos(yaw)) * 1.12
		face_head(w)
		return
	var n := windows.size()
	if not windows.has(w) and n > 0:
		yaw += deg_to_rad(-28.0 * ((n + 1) / 2) * (1 if n % 2 == 1 else -1))
	var dist := 1.45 + w.meters.x * 0.15
	if not App.xr:
		dist = maxf(w.meters.y * 1.22, w.meters.x * 0.72)       # 電腦版：視窗占畫面高度約八成，字才夠大
	var p := hp + Vector3(-sin(yaw), 0, -cos(yaw)) * dist
	p.y = hp.y - (0.08 if App.xr else 0.05)
	w.global_position = p
	w.look_at(hp + (p - hp) * 2.0, Vector3.UP)


## 視窗不可埋進地板（坐著時頭比較低，往下移的控制面板會穿過虛擬客廳的地板）
func _keep_above_floor(w: Panel3D) -> void:
	var b := w.global_transform.basis
	var half_h: float = absf((b * Vector3(0, w.meters.y * 0.5, 0)).y)
	var low := w.global_position.y - half_h
	var floor_y := 0.25
	if low < floor_y:
		w.global_position.y += floor_y - low
		face_head(w)


## 視窗正對眼睛（含上下角度，但不歪斜）
func face_head(w: Node3D) -> void:
	var hp: Vector3 = user.head_pos()
	var p := w.global_position
	if p.distance_to(hp) > 0.05:
		w.look_at(p + (p - hp), Vector3.UP)


## 打開眼控鍵盤；按「送出」時呼叫 cb(文字)。鍵盤放在地球下方，像真的鍵盤一樣斜躺
func ask_text(prompt: String, init: String, cb: Callable, mode := "zh") -> void:
	close_keys()
	var k := EyeKeys.new()
	keys = Panel3D.make(self, k, Vector2i(1500, 700), 1.02 if App.xr else 0.84, Vector3.ZERO, 0.0, "鍵盤")
	keys.app_id = "keys"
	k.open(prompt, init, mode)
	k.submitted.connect(func(t): close_keys(); cb.call(t))
	var y: float = world.globe._yaw + deg_to_rad(7.0)
	var hp: Vector3 = world.globe._anchor
	keys.global_position = hp + Vector3(-sin(y), 0, -cos(y)) * 0.86 + Vector3(0, -0.47 if App.xr else -0.335, 0)
	face_head(keys)
	if _typebar:
		_typebar.visible = true
		_type.text = init
		_type.placeholder_text = prompt + "（可直接用鍵盤打字，Enter 送出）"
		_type.grab_focus()


func close_keys() -> void:
	if keys and is_instance_valid(keys):
		keys.queue_free()
	keys = null
	if _typebar:
		_typebar.visible = false
		_type.release_focus()


func typing() -> bool:
	return _type != null and _type.has_focus()


var _typebar: PanelContainer
var _type: LineEdit


func close_window(w: Panel3D) -> void:
	if not is_instance_valid(w):
		return
	if w.ui.has_method("on_close"):
		w.ui.on_close()
	windows.erase(w)
	w.queue_free()
	if windows.is_empty():
		go_home()


## 免手模式切換：用字幕告訴使用者怎麼不用手也能點選
func hands_free_changed(on: bool) -> void:
	if tutor_on:
		return
	if on:
		_show_sub("沒有偵測到手：已改用「注視停留」——看著按鈕約 %.1f 秒就會點選（會出現進度圈）。也可以刻意閉眼約半秒再張開來點選。" % user.dwell_time())
	else:
		_show_sub("偵測到手了：捏一下手指就能點選。")
	get_tree().create_timer(7.0).timeout.connect(func(): if not tutor_on and not Snd.speaking(): _show_sub(""))


func tab_click(key: String) -> void:
	match key:
		"apps": go_home()
		"env": open_app("env")
		"user": open_app("account")
		"tutor": start_tutorial()


## 手機：遊戲開始 → 視線轉回水平、收起控制面板（手機視角窄，面板會擋住前方）
func phone_game_started() -> void:
	user.level_view()
	set_windows_hidden(true)


var _windows_hidden := false
var _panel_btn: Button


func set_windows_hidden(h: bool) -> void:
	_windows_hidden = h
	for w in windows:
		w.visible = not h
		for a in w.find_children("*", "Area3D", true, false):
			if h:
				if not a.has_meta("layer0"):
					a.set_meta("layer0", a.collision_layer)
				a.collision_layer = 0
			elif a.has_meta("layer0"):
				a.collision_layer = a.get_meta("layer0")
				a.remove_meta("layer0")
	if _panel_btn:
		_panel_btn.visible = App.phone and not windows.is_empty()
		_panel_btn.text = "顯示面板" if h else "收起面板"


## 手機：視線轉回水平，主畫面移到正前方
func recenter_view() -> void:
	user.level_view()
	launcher.recenter(user.head_pos(), user.head_yaw())


## 關閉程式。引擎最後釋放資源時會當掉：Windows（Intel Vulkan）偶爾堆積損毀 c0000374，macOS 則是 SIGSEGV，
## 所以自己先存檔、停止下載與同步，再直接結束，不走引擎的收尾。伺服器會發現本程式不在了而自行正常關閉。
static var DIRECT_EXIT := OS.get_name() in ["Windows", "macOS"]
var _leaving := false


func bye() -> void:
	if _leaving:
		return
	_leaving = true
	Eye.stop_tobii()
	Sync.stop()
	App.save()
	if not DIRECT_EXIT:
		get_tree().quit()
		return
	Tiles.stop_writing()
	await get_tree().create_timer(0.25).timeout          # 讓離線通知送出去、正在寫的快取檔寫完
	OS.kill(OS.get_process_id())


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST and DIRECT_EXIT:
		bye()
	if what == NOTIFICATION_WM_GO_BACK_REQUEST:
		go_home()                                    # 手機返回鍵／返回手勢＝回主畫面


func go_home() -> void:
	if App.phone:
		user.level_view()
		if _windows_hidden:
			set_windows_hidden(false)
	if not tutor_on:
		Snd.stop_voice()
	launcher.recenter(user.head_pos(), user.head_yaw())
	launcher.set_shown(true)
	for w in windows.duplicate():
		if w.ui.has_method("on_close"):
			w.ui.on_close()
		w.queue_free()
	windows.clear()
	close_keys()
	world.leave()


func window(id: String) -> Panel3D:
	if id == "keys":
		return keys
	for w in windows:
		if w.app_id == id:
			return w
	return null


func show_cursor() -> bool:
	return App.xr or Eye.source != "mouse"


# ================= 拖曳（移動視窗、縮放、翻頁） =================

func start_drag(w, kind: String) -> void:
	var ray: Array = user.drag_ray()
	_drag_done_moved = false
	_drag = {"kind": kind, "w": w, "ray0": ray, "hand0": user.pinch_pos(), "moved": 0.0, "yaw_prev": _ray_yaw(ray)}
	if w:
		_drag.pos0 = (w as Panel3D).global_position
		_drag.width0 = (w as Panel3D).width_m()


func on_press_begin(_hit) -> bool:
	return false


func on_press_end() -> void:
	if _drag.get("kind", "") == "carousel":
		launcher.snap_page()
	_drag_done_moved = float(_drag.get("moved", 0.0)) > 0.04
	_drag = {}


var _drag_done_moved := false


func drag_moved() -> bool:
	return _drag_done_moved or float(_drag.get("moved", 0.0)) > 0.04


func _ray_yaw(ray: Array) -> float:
	var d: Vector3 = ray[1]
	return atan2(-d.x, -d.z)


func _update_drag() -> void:
	if _drag.is_empty():
		return
	var ray: Array = user.drag_ray()
	var hp: Vector3 = user.head_pos()
	var hand = user.pinch_pos()
	var hand0 = _drag.hand0
	match str(_drag.kind):
		"globe", "table":
			var dx := 0.0
			var dy := 0.0
			if hand != null and hand0 != null:             # 手：移動 10 公分≈轉 12 度
				var lc: Vector3 = ((hand as Vector3) - (_drag.get("hp", hand0) as Vector3)).rotated(Vector3.UP, -float(world.globe._yaw))
				_drag.hp = hand
				dx = lc.x * 120.0
				dy = lc.y * 120.0
			else:
				var y := _ray_yaw(ray)
				var p := rad_to_deg(asin(clampf((ray[1] as Vector3).y, -1.0, 1.0)))
				dx = -rad_to_deg(wrapf(y - float(_drag.yaw_prev), -PI, PI))
				dy = p - float(_drag.get("pp", p))
				_drag.yaw_prev = y
				_drag.pp = p
			_drag.moved = float(_drag.moved) + (absf(dx) + absf(dy)) * 0.03
			if float(_drag.moved) > 0.04:
				world.drag(str(_drag.kind), dx, dy)
		"carousel":
			var dy: float
			if hand != null and hand0 != null:
				var local: Vector3 = ((hand as Vector3) - (hand0 as Vector3)).rotated(Vector3.UP, -launcher.rotation.y)
				dy = local.x * 120.0 - float(_drag.get("acc", 0.0))
				_drag.acc = local.x * 120.0
			else:
				var y := _ray_yaw(ray)
				dy = -rad_to_deg(wrapf(y - float(_drag.yaw_prev), -PI, PI)) * 1.6
				_drag.yaw_prev = y
			launcher.scroll_by(dy)
			_drag.moved = float(_drag.moved) + absf(dy) * 0.01
		"move":
			var w: Panel3D = _drag.w
			if not is_instance_valid(w):
				return
			var dist := maxf(0.6, (_drag.pos0 as Vector3).distance_to(hp))
			var target: Vector3
			if hand != null and hand0 != null:
				target = _drag.pos0 + (hand - hand0) * 3.0
				target = hp + (target - hp).normalized() * dist
			else:
				target = ray[0] + (ray[1] as Vector3) * dist + Vector3(0, w.meters.y * w.scale.y / 2 + 0.05, 0)
			_drag.moved = (target - w.global_position).length() + float(_drag.moved)
			w.global_position = w.global_position.lerp(target, 0.5)
			w.look_at(hp + (w.global_position - hp) * 2.0, Vector3.UP)
		"resize":
			var w: Panel3D = _drag.w
			if not is_instance_valid(w):
				return
			var k := 1.0
			if hand != null and hand0 != null:
				var local: Vector3 = w.global_transform.basis.inverse() * ((hand as Vector3) - (hand0 as Vector3))
				k = 1.0 + (local.x - local.y) * 2.0
			else:
				var plane := Plane(w.global_transform.basis.z, w.global_position)
				var p0 = plane.intersects_ray(_drag.ray0[0], _drag.ray0[1])
				var p1 = plane.intersects_ray(ray[0], ray[1])
				if p0 != null and p1 != null:
					var c := w.global_position
					k = maxf(0.2, (p1 - c).length() / maxf(0.05, (p0 - c).length()))
			w.set_width(float(_drag.width0) * k)
			_drag.moved = 1.0


func wheel(amount: float) -> void:
	if launcher.shown:
		launcher.scroll_by(-amount * 25.0)
		_wheel_snap_t = 0.35
	else:
		world.wheel(amount)


var _wheel_snap_t := 0.0


var _dwell_ring: MeshInstance3D
var pause_btn: Node3D
var pause_area: Area3D
var _pause_lbl: Label3D
var _pause_disc: MeshInstance3D


## 「暫停／繼續 注視點選」按鈕：免手時眼睛想休息、只是瀏覽，就看著它暫停，避免誤點
func _build_pause_btn() -> void:
	pause_btn = Node3D.new()
	pause_btn.top_level = true
	pause_btn.visible = false
	add_child(pause_btn)
	_pause_disc = MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.095
	cm.bottom_radius = 0.095
	cm.height = 0.01
	_pause_disc.mesh = cm
	_pause_disc.rotation.x = PI / 2
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.12, 0.14, 0.18, 0.85)
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.no_depth_test = true
	m.render_priority = 5
	_pause_disc.material_override = m
	pause_btn.add_child(_pause_disc)
	_pause_lbl = Label3D.new()
	_pause_lbl.font = load("res://assets/fonts/ui_font.tres")
	_pause_lbl.font_size = 34
	_pause_lbl.pixel_size = 0.00075
	_pause_lbl.position.z = 0.01
	_pause_lbl.no_depth_test = true
	_pause_lbl.render_priority = 6
	_pause_lbl.outline_size = 10
	pause_btn.add_child(_pause_lbl)
	pause_area = Area3D.new()
	pause_area.collision_layer = 4
	pause_area.collision_mask = 0
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = Vector3(0.2, 0.2, 0.03)
	cs.shape = bs
	pause_area.add_child(cs)
	pause_btn.add_child(pause_area)
	pause_area.set_meta("on_click", func():
		if App.level("HAND") < 1:
			_note("管理員沒有開放「偵測雙手」給這個帳號，目前用注視停留、眨眼或手把操作。")
			return
		App.settings.hands_on = not App.settings.hands_on
		App.save()
		Snd.play("chime", 0.6)
		hands_note()
		_refresh_pause())
	pause_area.set_meta("on_hover", func(on: bool): _pause_disc.scale = Vector3.ONE * (1.15 if on else 1.0))
	_refresh_pause()
	_build_pt_btn()


func _note(t: String, secs := 6.0) -> void:
	_show_sub(t)
	get_tree().create_timer(secs).timeout.connect(func(): if not tutor_on and not Snd.speaking(): _show_sub(""))


func hands_note() -> void:
	_note("偵測雙手：使用。手在鏡頭前時用捏合點選；雙手放下 3 秒會自動改用注視停留。" if App.settings.hands_on else "偵測雙手：禁止。手放在哪裡都沒關係，看著目標約 %.1f 秒就會點選。" % user.dwell_time())


var _pt_btn: Node3D
var _pt_lbl: Label3D
var _pt_area: Area3D


## 「通透模式 開／關」按鈕（只在頭盔上顯示，跟「暫停偵測雙手」並排在右邊）
func _build_pt_btn() -> void:
	_pt_btn = Node3D.new()
	pause_btn.add_child(_pt_btn)
	_pt_btn.position = Vector3(-0.23, 0, 0)
	var disc := MeshInstance3D.new()
	disc.mesh = _pause_disc.mesh
	disc.rotation.x = PI / 2
	disc.material_override = _pause_disc.material_override
	_pt_btn.add_child(disc)
	_pt_lbl = Label3D.new()
	_pt_lbl.font = load("res://assets/fonts/ui_font.tres")
	_pt_lbl.font_size = 34
	_pt_lbl.pixel_size = 0.00075
	_pt_lbl.position.z = 0.01
	_pt_lbl.no_depth_test = true
	_pt_lbl.render_priority = 6
	_pt_lbl.outline_size = 10
	_pt_btn.add_child(_pt_lbl)
	_pt_area = Area3D.new()
	_pt_area.collision_layer = 4
	_pt_area.collision_mask = 0
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = Vector3(0.2, 0.2, 0.03)
	cs.shape = bs
	_pt_area.add_child(cs)
	_pt_btn.add_child(_pt_area)
	_pt_area.set_meta("on_click", func():
		toggle_passthrough())
	_pt_area.set_meta("on_hover", func(on: bool): disc.scale = Vector3.ONE * (1.15 if on else 1.0))
	refresh_pt_btn()
	_build_skip_btn()


var _skip_btn: Node3D
var _skip_area: Area3D


## 頭盔：教學進行中，正前方下面的「跳過教學」（注視停留、捏合、手把都能按）
func _build_skip_btn() -> void:
	_skip_btn = Node3D.new()
	_skip_btn.top_level = true
	_skip_btn.visible = false
	add_child(_skip_btn)
	var disc := MeshInstance3D.new()
	disc.mesh = _pause_disc.mesh
	disc.rotation.x = PI / 2
	disc.material_override = _pause_disc.material_override
	_skip_btn.add_child(disc)
	var l := _pt_lbl.duplicate() as Label3D
	l.text = "跳過教學\nSkip"
	l.modulate = Color(1.0, 0.85, 0.4)
	_skip_btn.add_child(l)
	_skip_area = _pt_area.duplicate() as Area3D
	_skip_area.collision_layer = 0
	_skip_btn.add_child(_skip_area)
	_skip_area.set_meta("on_click", stop_tutorial)
	_skip_area.set_meta("on_hover", func(on: bool): disc.scale = Vector3.ONE * (1.15 if on else 1.0))


func _update_skip_btn(dt: float) -> void:
	if _skip_btn == null:
		return
	var show: bool = tutor_on and (App.xr or App.args.has("skip3d"))
	_skip_area.collision_layer = 4 if show else 0
	if show:
		var hp: Vector3 = user.head_pos()
		var yaw: float = user.head_yaw()
		var want := hp + Vector3(-sin(yaw), 0, -cos(yaw)) * 0.9 + Vector3(0, -0.52, 0)
		if not _skip_btn.visible or _skip_btn.global_position.distance_to(want) > 0.45:
			_skip_btn.set_meta("target", want)
		var tgt: Vector3 = _skip_btn.get_meta("target", want)
		_skip_btn.global_position = _skip_btn.global_position.lerp(tgt, clampf(dt * 2.5, 0, 1)) if _skip_btn.visible else tgt
		_skip_btn.look_at(hp, Vector3.UP)
		_skip_btn.rotate_object_local(Vector3.UP, PI)
	_skip_btn.visible = show


func toggle_passthrough() -> void:
	if not App.pass_allowed():
		_note("管理員沒有開放「通透模式」給這個帳號。")
		return
	var on: bool = not bool(env.call("is_passthrough"))
	env.call("set_passthrough", on)
	Snd.play("chime", 0.6)
	_note(("通透模式：使用。看得到真實房間，地球就浮在房間裡。" if App.passthrough else "通透模式：使用。離開置身現場後就會看到真實房間。") if on else "通透模式：禁止。回到虛擬場景。", 5.0)
	refresh_pt_btn()


func refresh_pt_btn() -> void:
	if _pt_lbl == null:
		return
	var on: bool = bool(env.call("is_passthrough"))
	_pt_lbl.text = "通透模式\n使用中" if on else "通透模式\n禁止"
	_pt_lbl.modulate = Color(0.45, 1.0, 0.75) if on else Color(1, 1, 1)
	_pt_btn.visible = App.xr
	_pt_area.collision_layer = 4 if App.xr else 0


func _refresh_pause() -> void:
	if _pause_lbl == null:
		return
	var on: bool = App.hands_allowed()
	_pause_lbl.text = "偵測雙手\n使用中" if on else "偵測雙手\n禁止"
	_pause_lbl.modulate = Color(0.45, 1.0, 0.75) if on else Color(1.0, 0.8, 0.35)


func _update_pause_btn(dt: float) -> void:
	if pause_btn == null:
		return
	var show: bool = App.xr      # 頭盔裡永遠在：這顆按鈕本身隨時都能用注視停留點選
	pause_btn.visible = show
	pause_area.collision_layer = 4 if show else 0
	if _pt_area:
		_pt_area.collision_layer = 4 if show and App.xr else 0
	if not show:
		return
	# 跟著頭慢慢移動，停在正前方偏下（低頭就看得到，平常不擋視線）
	var hp: Vector3 = user.head_pos()
	var yaw: float = user.head_yaw()
	yaw += deg_to_rad(37.0)                              # 放左下角，不擋地球與鍵盤
	var want := hp + Vector3(-sin(yaw), 0, -cos(yaw)) * 0.9 + Vector3(0, -0.46, 0)
	if pause_btn.global_position.distance_to(want) > 0.35 or not pause_btn.has_meta("placed"):
		pause_btn.set_meta("placed", true)
		pause_btn.set_meta("target", want)
	var tgt: Vector3 = pause_btn.get_meta("target", want)
	pause_btn.global_position = pause_btn.global_position.lerp(tgt, clampf(dt * 2.5, 0, 1)) if pause_btn.global_position != Vector3.ZERO else tgt
	pause_btn.look_at(hp, Vector3.UP)
	pause_btn.rotate_object_local(Vector3.UP, PI)
var _dwell_seen := 0


## 注視停留進度（3D 圖示）：光圈從大縮小，縮到圖示大小就點下去
func show_dwell(obj: Area3D, k: float) -> void:
	if _dwell_ring == null:
		_dwell_ring = MeshInstance3D.new()
		var tm := TorusMesh.new()
		tm.inner_radius = 0.105
		tm.outer_radius = 0.118
		tm.rings = 48
		_dwell_ring.mesh = tm
		var m := Kit.emit(Ui.TEAL, 2.0)
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.no_depth_test = true
		_dwell_ring.material_override = m
		_dwell_ring.top_level = true
		add_child(_dwell_ring)
	if obj == null or k <= 0.0:
		_dwell_ring.visible = false
		return
	_dwell_seen = Engine.get_process_frames()
	var p: Node3D = obj.get_parent() as Node3D
	_dwell_ring.visible = true
	_dwell_ring.global_position = p.global_position + p.global_transform.basis.z * 0.02
	_dwell_ring.global_basis = p.global_basis.scaled(Vector3.ONE * lerpf(1.6, 1.0, k)) * Basis(Vector3.RIGHT, PI / 2)
	(_dwell_ring.material_override as StandardMaterial3D).albedo_color.a = lerpf(0.3, 1.0, k)


# ================= 每格 =================

func _process(dt: float) -> void:
	if _panel_btn:
		_panel_btn.visible = not windows.is_empty()
	_update_pause_btn(dt)
	_update_skip_btn(dt)
	if _dwell_ring and _dwell_ring.visible and Engine.get_process_frames() - _dwell_seen > 2:
		_dwell_ring.visible = false
	_update_drag()
	if _wheel_snap_t > 0.0:
		_wheel_snap_t -= dt
		if _wheel_snap_t <= 0.0:
			launcher.snap_page()
	if _status:
		_status.text = "使用者：%s（%s）　眼睛：%s　%s%s" % [App.user_name(), App.role_name(), Eye.source_text(),
			"已連線伺服器" if Net.is_online() else "單機模式", "　有新版本！" if Updater.has_update else ""]
	if _sub3d and _sub3d.visible:
		var hp: Vector3 = user.head_pos()
		# 鎖在頭上：跟著頭的方向（含歪頭）一起轉，字幕永遠在視野下方、對眼睛來說是水平的
		var hb: Basis = user.head.global_transform.basis.orthonormalized()
		var want := hp + hb * Vector3(0, -0.44, -1.15)
		_sub3d.global_position = _sub3d.global_position.lerp(want, clampf(dt * 12.0, 0, 1))
		_sub3d.global_basis = _sub3d.global_basis.orthonormalized().slerp(hb, clampf(dt * 12.0, 0, 1))
	if _spot.visible:
		_spot.scale = Vector3.ONE * float(_spot.get_meta("s", 1.0)) * (1.0 + 0.06 * sin(Time.get_ticks_msec() / 150.0))


# ================= 電腦版介面 =================

func _build_hud() -> void:
	hud = CanvasLayer.new()
	add_child(hud)
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.theme = Ui.theme()
	hud.add_child(root)
	var tl := PanelContainer.new()
	tl.add_theme_stylebox_override("panel", Ui.card(Color(0.1, 0.11, 0.12, 0.7), 18, 12))
	tl.position = Vector2(12, 12)
	root.add_child(tl)
	var tv := Ui.vbox(tl, 2)
	var th := Ui.hbox(tv, 8)
	var ic := TextureRect.new()
	ic.texture = load("res://icon.png")
	ic.custom_minimum_size = Vector2(34, 34)
	ic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	ic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	th.add_child(ic)
	Ui.label(th, App.APP_NAME + ("（手機陪伴版）" if App.phone else ""), 22, Color.WHITE)
	_status = Ui.label(tv, "", 15, Ui.MUTED)
	var tr := HBoxContainer.new()
	tr.add_theme_constant_override("separation", 8)
	root.add_child(tr)
	Ui.button(tr, "主畫面", go_home, 18)
	if App.phone:
		_panel_btn = Ui.button(tr, "收起面板", func(): set_windows_hidden(not _windows_hidden), 18)
		_panel_btn.visible = false
		Ui.button(tr, "◎ 回正", recenter_view, 18)
	Ui.button(tr, "語音教學", start_tutorial, 18, Ui.WARM)
	Ui.button(tr, "設定", func(): open_app("settings"), 18)
	tr.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	tr.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT, Control.PRESET_MODE_MINSIZE, 12)
	_typebar = PanelContainer.new()
	_typebar.add_theme_stylebox_override("panel", Ui.card(Color(0.05, 0.06, 0.08, 0.9), 16, 10))
	_typebar.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_typebar.position = Vector2(-330, 84)
	_typebar.visible = false
	root.add_child(_typebar)
	_type = LineEdit.new()
	_type.custom_minimum_size = Vector2(640, 40)
	_type.add_theme_font_size_override("font_size", 22)
	_typebar.add_child(_type)
	_type.text_changed.connect(func(t):
		if keys:
			(keys.ui as EyeKeys).set_text(t))
	_type.text_submitted.connect(func(t):
		if keys and t.strip_edges() != "":
			(keys.ui as EyeKeys).set_text(t)
			(keys.ui as EyeKeys)._submit())
	var help_t := "滑鼠＝眼睛（看哪裡）　左鍵＝捏一下（點選）　左鍵拖曳＝轉動地球／搬移視窗　滾輪＝拉近拉遠　右鍵拖曳＝轉頭　Esc＝回主畫面"
	if App.phone:
		help_t = "手指點哪裡＝看哪裡＋點選　按住拖曳＝翻頁／搬移　轉動手機或兩指拖曳＝轉頭　放開手指＝用中央準心看"
	var help := Ui.label(root, help_t, 15, Color.WHITE)
	help.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.7))
	help.add_theme_constant_override("outline_size", 5)
	help.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	help.position = Vector2(14, -30)
	_sub = PanelContainer.new()
	_sub.add_theme_stylebox_override("panel", Ui.card(Color(0.05, 0.06, 0.08, 0.85), 22, 18))
	_sub.custom_minimum_size = Vector2(900, 0)
	if App.phone:                                   # 手機：字幕放上方，不擋住視窗
		_sub.set_anchors_preset(Control.PRESET_CENTER_TOP)
		_sub.position = Vector2(-450, 70)
	else:
		_sub.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
		_sub.position = Vector2(-450, -175)
	_sub.visible = false
	root.add_child(_sub)
	var sv := Ui.vbox(_sub, 8)
	_sub_lbl = Ui.label(sv, "", 24, Color.WHITE, true)
	var skip := Ui.button(sv, "跳過教學", stop_tutorial, 18)
	skip.size_flags_horizontal = Control.SIZE_SHRINK_END
	skip.name = "Skip"


func _build_xr_subtitles() -> void:
	_sub3d = Label3D.new()
	_sub3d.font = load("res://assets/fonts/ui_font.tres")
	_sub3d.font_size = 40
	_sub3d.pixel_size = 0.0014
	_sub3d.width = 860
	_sub3d.autowrap_mode = TextServer.AUTOWRAP_ARBITRARY
	_sub3d.outline_size = 14
	_sub3d.outline_modulate = Color(0, 0, 0, 0.85)
	_sub3d.no_depth_test = true
	_sub3d.render_priority = 10
	_sub3d.visible = false
	add_child(_sub3d)


func _show_sub(text: String) -> void:
	var on := text != "" and bool(App.settings.subtitles)
	if _sub:
		_sub.visible = on
		_sub_lbl.text = text
		if not App.phone:                    # 眼控鍵盤開著時，字幕移到上方，不蓋住鍵盤
			var top := is_instance_valid(keys)
			var vp := get_viewport().get_visible_rect().size
			_sub.set_anchors_preset(Control.PRESET_TOP_LEFT)
			_sub.size = Vector2(900, 0)
			_sub.position = Vector2((vp.x - 900.0) / 2.0, 150.0 if top else vp.y - 175.0)
		(_sub.find_child("Skip", true, false) as Control).visible = tutor_on
	if _sub3d:
		_sub3d.visible = on
		_sub3d.text = text


# ================= 語音動態教學 =================
## 每一步：念一句真人語音，聚光圈移到要看的地方，模擬眼動（虛擬示範）的視線點也會移過去，必要時自動示範操作。

const TUTOR := [
	{"id": "t01", "at": "home"},
	{"id": "t02", "at": "icon:explore", "hover": "explore"},
	{"id": "t03", "at": "icon:calib", "hover": "calib"},
	{"id": "t04", "at": "globe", "do": "open:explore"},
	{"id": "t05", "at": "globe", "do": "turn"},
	{"id": "t06", "at": "globe", "do": "zoom"},
	{"id": "t07", "at": "win:explore", "do": "land"},
	{"id": "t08", "at": "icon:seek", "do": "home", "hover": "seek"},
	{"id": "t09", "at": "icon:person", "hover": "person"},
	{"id": "t10", "at": "icon:typing", "hover": "typing"},
	{"id": "t11", "at": "keys", "do": "keys"},
	{"id": "t12", "at": "icon:sync", "do": "home", "hover": "sync"},
	{"id": "t13", "at": "icon:env", "hover": "env"},
	{"id": "t14", "at": "home"},
]


func _first_run() -> void:
	await get_tree().create_timer(1.5).timeout
	start_tutorial()


func start_tutorial() -> void:
	if tutor_on:
		return
	go_home()
	launcher.go_page(0)
	tutor_on = true
	_tutor_skip = false
	user.frozen = not App.xr
	var fast := App.args.has("tutor-fast")
	var prev_sim = App.settings.pc_gaze
	if not App.xr:
		App.settings.pc_gaze = "sim"          # 電腦版：用模擬眼動示範「視線移到哪裡」
	for st in TUTOR:
		if _tutor_skip:
			break
		var target := _do_step(st)
		_spot_at(target)
		if target != Vector3.INF and not App.xr:
			Eye.demo_target = user.screen_point(target)
		Snd.say(st.id)
		if fast:
			await get_tree().create_timer(0.7).timeout
			if App.args.has("shot-tutor"):
				await RenderingServer.frame_post_draw
				get_viewport().get_texture().get_image().save_png(App.arg("shot-tutor") + "_%s.png" % st.id)
			Snd.stop_voice()
		else:
			await Snd.line_finished
			await get_tree().create_timer(0.5).timeout
	Eye.demo_target = null
	App.settings.pc_gaze = prev_sim
	_spot.visible = false
	for a in launcher.icons:
		(launcher.icons[a] as Node3D).set_meta("hover", false)
	_show_sub("")
	tutor_on = false
	user.frozen = false
	go_home()
	App.settings.tutorial_done = true
	App.save()
	print("TUTOR_DONE spoken=", Snd.spoken_log.size())


func stop_tutorial() -> void:
	_tutor_skip = true
	Snd.stop_voice()


func _do_step(st: Dictionary) -> Vector3:
	for a in launcher.icons:
		(launcher.icons[a] as Node3D).set_meta("hover", false)
	var d := str(st.get("do", ""))
	if d.begins_with("open:"):
		open_app(d.substr(5))
	elif d == "home":
		go_home()
	elif d == "turn":
		world.globe.fly_to(48.86, 2.35, 1.0, 5.0)
	elif d == "zoom":
		world.globe.fly_to(25.03, 121.56, 3.0, 5.0)
	elif d == "land":
		world.land(25.0339, 121.5645, 2200, "台北 101")
	elif d == "keys":
		open_app("search")
		ask_text("輸入地名、地址或人物", "台北", func(_t): pass)
	if st.has("hover"):
		(launcher.icons[st.hover] as Node3D).set_meta("hover", true)
	var at := str(st.at)
	if at == "home":
		return Vector3.INF
	if at.begins_with("icon:"):
		var id := at.substr(5)
		launcher.go_page(launcher.page_of(id))
		return launcher.icon_pos(id)
	if at == "globe":
		return world.globe.world_of(world.globe.lat, world.globe.lon, 1.0)
	if at == "keys":
		return keys.global_position if keys else Vector3.INF
	if at == "tabs":
		return launcher.tabs.global_position
	if at.begins_with("tab:"):
		return launcher.tab_area(at.substr(4)).global_position
	var w := window(at.get_slice(":", 1))
	if w:
		if at.begins_with("bar:"):
			return w.bar.global_position
		if at.begins_with("grip:"):
			return w.grip.global_position
		return w.global_position
	return Vector3.INF


func _build_spot() -> void:
	_spot = Node3D.new()
	add_child(_spot)
	var ring := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = 0.12
	tm.outer_radius = 0.135
	ring.mesh = tm
	ring.rotation_degrees.x = 90
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = Color(1.0, 0.78, 0.25)
	m.no_depth_test = true
	m.render_priority = 5
	ring.material_override = m
	_spot.add_child(ring)
	_spot.visible = false


func _spot_at(p: Vector3) -> void:
	if p == Vector3.INF:
		_spot.visible = false
		return
	_spot.visible = true
	var hp: Vector3 = user.head_pos()
	_spot.global_position = p + (hp - p).normalized() * 0.03
	_spot.look_at(hp, Vector3.UP)
	_spot.set_meta("s", 0.55 if p.distance_to(launcher.tabs.global_position) < 0.3 else 1.0)


# ================= 測試 =================

func _run_test() -> void:
	if not App.test_mode:
		return
	await get_tree().create_timer(float(App.arg("wait", "1.5"))).timeout
	if App.args.has("open"):
		for id in App.arg("open").split(","):
			open_app(id)
			await get_tree().create_timer(0.6).timeout
	if App.args.has("press"):
		for item in App.arg("press").split(";"):
			var kv := item.split(":", true, 1)
			if kv[0] == "app":
				if kv[1].begins_with("connect="):
					Net.connect_to(kv[1].substr(8))
				elif kv[1] == "home":
					go_home()
				elif kv[1].begins_with("fly="):              # app:fly=緯,經,倍率
					var g := kv[1].substr(4).split(",")
					world.globe.fly_to(float(g[0]), float(g[1]), float(g[2]), 0.5)
				elif kv[1].begins_with("land="):             # app:land=緯,經,寬,名稱
					var g := kv[1].substr(5).split(",")
					print("LAND ", await world.land(float(g[0]), float(g[1]), float(g[2]), g[3]))
				elif kv[1].begins_with("pick="):             # app:pick=緯,經
					var g := kv[1].substr(5).split(",")
					world.globe.picked.emit(float(g[0]), float(g[1]))
				elif kv[1].begins_with("host="):             # app:host=同步碼
					Sync._begin("host", kv[1].substr(5))
				elif kv[1].begins_with("view="):
					open_app("sync").ui.view(kv[1].substr(5))
				elif kv[1].begins_with("query="):
					Sync.send_query(kv[1].substr(6))
				elif kv[1].begins_with("find="):             # app:find=person,文字（線上查詢）
					var g := kv[1].substr(5).split(",")
					window("search").ui.run(g[1])
					window("search").ui._online(g[0])
				elif kv[1].begins_with("login="):            # 虛擬測試帳號（app:login=帳號,PIN）
					var g := kv[1].substr(6).split(",")
					print("LOGIN ", g[0], " err=", await Net.login_pin(g[0], g[1]))
				elif kv[1].begins_with("deny="):             # 模擬管理員把某些權限改成 0
					for f in kv[1].substr(5).split(","):
						App.user().perms[f] = 0
					App.perms_changed()
				elif kv[1] == "status":
					print("SYNC ", Sync.status_text(), " | ", Sync.peer_text.replace("\n", " / "), " | ", world.state())
				elif kv[1].begins_with("wait="):
					await get_tree().create_timer(float(kv[1].substr(5))).timeout
				elif kv[1].begins_with("shot="):
					await RenderingServer.frame_post_draw
					get_viewport().get_texture().get_image().save_png(kv[1].substr(5))
				elif kv[1] == "ring":
					while world.city._ring_busy:
						await get_tree().process_frame
				elif kv[1].begins_with("at="):               # app:at=東,離地高,南（飛行位置，公尺）
					var g := kv[1].substr(3).split(",")
					world.city.fp = Vector3(float(g[0]), world.city.ground(float(g[0]), float(g[2])) + float(g[1]), float(g[2]))
				elif kv[1] == "hud":                         # 截圖時隱藏主畫面圖示與電腦版狀態列
					hud.visible = false
					launcher.visible = false
				elif kv[1] == "fps":                         # 連續 3 秒的平均每秒幀數
					var vp := get_viewport().get_viewport_rid()
					RenderingServer.viewport_set_measure_render_time(vp, true)
					var f0 := Engine.get_process_frames()
					await get_tree().create_timer(3.0).timeout
					print("FPS ", (Engine.get_process_frames() - f0) / 3.0, " cpu=", snappedf(RenderingServer.viewport_get_measured_render_time_cpu(vp), 0.1), " gpu=", snappedf(RenderingServer.viewport_get_measured_render_time_gpu(vp), 0.1), " proc=", snappedf(Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0, 0.1), " draws=", Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME), " tri=", Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME), " vram_mb=", int(Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / 1048576))
				elif kv[1] == "skip":                        # 開始教學，2 秒後按頭盔的「跳過教學」
					start_tutorial.call_deferred()
					await get_tree().create_timer(2.5).timeout
					var sc: Dictionary = {"on": tutor_on, "shown": _skip_btn.visible, "layer": _skip_area.collision_layer}
					(_skip_area.get_meta("on_click") as Callable).call()
					await get_tree().create_timer(1.5).timeout
					print("SKIP ", sc, " after=", tutor_on)
				elif kv[1] == "hide":
					for c in world.city.land.get_children():
						if c is Node3D and not c is MeshInstance3D:
							c.visible = false
				elif kv[1] == "fly":
					world.city.show_fly()
				elif kv[1].begins_with("look="):             # app:look=偏航度,俯仰度
					var g := kv[1].substr(5).split(",")
					user.follow_look(deg_to_rad(float(g[0])), deg_to_rad(float(g[1])), 1.0)
				elif kv[1].begins_with("call="):         # app:call=calib.demo_run（呼叫 App 的測試函式）
					var mm := kv[1].substr(5).split(".")
					var w := window(mm[0])
					var tgt: Object = launcher if mm[0] == "launcher" else (w.ui if w else null)
					print("CALL ", kv[1], " -> ", await tgt.call(mm[1]) if tgt and tgt.has_method(mm[1]) else "none")
				print("APP ", kv[1], " net=", Net.status)
				await get_tree().create_timer(1.5).timeout
				continue
			var w := window(kv[0])
			print("PRESS ", item, " -> ", w.press_text(kv[1]) if w else "no window")
			await get_tree().create_timer(float(App.arg("step", "0.8"))).timeout
	if App.args.has("tutor"):
		await start_tutorial()
	await get_tree().create_timer(float(App.arg("after", "0.8"))).timeout
	if App.args.has("shot"):
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(App.arg("shot"))
		print("SHOT ", App.arg("shot"))
	if App.args.has("shot-hd"):                 # 商店截圖：離螢幕 2560×1440，只拍 3D 空間（不含電腦版上方狀態列）
		var cam0 := get_viewport().get_camera_3d()
		var sv := SubViewport.new()
		sv.size = Vector2i(2560, 1440)
		sv.world_3d = get_viewport().world_3d
		sv.msaa_3d = Viewport.MSAA_4X
		sv.render_target_update_mode = SubViewport.UPDATE_ALWAYS
		var cam := Camera3D.new()
		cam.fov = float(App.arg("fov", str(cam0.fov)))
		cam.near = cam0.near
		cam.far = cam0.far
		cam.environment = cam0.environment
		sv.add_child(cam)
		add_child(sv)
		cam.global_transform = cam0.global_transform
		cam.current = true
		for i in 4:
			await RenderingServer.frame_post_draw
		sv.get_texture().get_image().save_png(App.arg("shot-hd"))
		print("SHOT_HD ", App.arg("shot-hd"))
	print("TEST_OK xr=", App.xr, " windows=", windows.size(), " env=", env.mode, " records=", App.records.size(),
		" calibs=", App.calibs.size(), " gazes=", App.gazes.size(), " net=", Net.status, " user=", App.settings.user)
	if not App.args.has("stay"):
		bye()
