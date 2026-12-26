extends Node3D
## 使用者：「看」＋「捏」的空間操作。
##   視線就是游標（Quest Pro 眼動追蹤；電腦版是滑鼠／模擬眼動／Tobii 眼動儀）。
##   點一下：捏合拇指與食指（手部追蹤）、手把板機、滑鼠左鍵、空白鍵；也可開「注視停留」或「刻意眨眼」。
##   捏住不放再移動手（或滑鼠）＝拖曳：搬移視窗、轉動主畫面。
##   電腦版：按住右鍵拖曳＝轉頭；滾輪＝捲動；Home／Esc＝回主畫面。
##   手機陪伴版：手指點哪裡＝看哪裡＋捏一下；傾斜／轉動手機＝轉頭（陀螺儀）；兩指拖曳＝轉頭；
##   手指放開一會兒後，「眼睛」回到畫面中央的準心（像戴著頭盔用頭瞄準）。

signal home_requested

const MASK := 2 | 4               # 2 視窗面板、3 可點的物件（值 4）
const EYE_H := 1.25               # 坐著的眼睛高度（電腦版）

var xr := false
var origin: XROrigin3D
var xr_cam: XRCamera3D
var right: XRController3D
var left: XRController3D
var eyes: XRController3D
var cam: Camera3D
var head: Node3D
var gaze_dot: MeshInstance3D
var hand_dots := {}               # 手指尖小光點（看得到自己在捏）

var pointer_hit = null            # 本格的指標落點 {pos, normal, panel, obj}
var pressing := false
var _press_panel: Panel3D
var _press_obj: Area3D
var _hover_panel: Panel3D
var _hover_obj: Area3D
var _dwell_target = null
var _dwell_t := 0.0
var _dwell_lost := 0.0
var _smooth_dir := Vector3.FORWARD
var _yaw := 0.0
var _pitch := 0.0
var _look_drag := false
var away := false                 # 系統選單開著（App 沒有焦點）：不顯示手、不接受任何操作
var _pinch := {"left": false, "right": false}
var pinch_hand := ""              # 正在捏的手
var _ctrl_active_t := 0.0         # 最近用手把的時間（沒有眼動時改用手把雷射）
var laser: MeshInstance3D
var frozen := false
var _last_src := ""
var phone := false                # 手機陪伴版
var _touches := {}                # 目前按著的手指 index → 位置
var _phone_pt := Vector2.ZERO     # 手指最後點的位置
var _phone_t := 0.0               # 手指放開後還「看著」那裡的剩餘秒數
var _two_finger := false


func setup(p_xr: bool) -> void:
	xr = p_xr
	if xr:
		origin = XROrigin3D.new()
		add_child(origin)
		xr_cam = XRCamera3D.new()
		xr_cam.near = 0.03
		xr_cam.far = 400.0
		origin.add_child(xr_cam)
		right = XRController3D.new()
		right.tracker = "right_hand"
		right.pose = "aim"
		origin.add_child(right)
		left = XRController3D.new()
		left.tracker = "left_hand"
		left.pose = "aim"
		origin.add_child(left)
		eyes = XRController3D.new()
		eyes.tracker = "/user/eyes_ext"
		eyes.pose = "default"
		origin.add_child(eyes)
		for c in [right, left]:
			c.button_pressed.connect(_on_btn.bind(c, true))
			c.button_released.connect(_on_btn.bind(c, false))
		head = xr_cam
		var xi := XRServer.find_interface("OpenXR")
		if xi:
			xi.connect("session_visible", _set_away.bind(true))
			xi.connect("session_focussed", _set_away.bind(false))
		for h in ["left", "right"]:
			var m := Kit.sphere(self, 0.008, Vector3.ZERO, Kit.emit(Color(1, 1, 1), 2.0))
			m.top_level = true
			m.visible = false
			hand_dots[h] = m
	else:
		cam = Camera3D.new()
		cam.position.y = EYE_H
		cam.fov = 66.0
		phone = App.is_mobile()
		if phone:
			cam.fov = 52.0          # 手機寬螢幕：視角拉近，圖示才不會太小
		cam.near = 0.03
		cam.far = 400.0
		add_child(cam)
		cam.current = true
		head = cam
	laser = MeshInstance3D.new()
	var lm := CylinderMesh.new()
	lm.top_radius = 0.0025
	lm.bottom_radius = 0.0025
	lm.height = 1.0
	laser.mesh = lm
	laser.material_override = Kit.emit(Color(0.7, 0.9, 1.0, 0.8), 3.0)
	laser.visible = false
	laser.top_level = true
	add_child(laser)
	gaze_dot = Kit.sphere(self, 0.012, Vector3.ZERO, Kit.emit(Color(1, 1, 1), 2.5))
	gaze_dot.top_level = true
	gaze_dot.visible = false
	Eye.blinked.connect(func(): _click_once("blink"))


func head_pos() -> Vector3:
	return head.global_position


func look_dir() -> Vector3:
	return -head.global_transform.basis.z


func head_yaw() -> float:
	var f := look_dir()
	return atan2(-f.x, -f.z)


## 電腦版：轉頭看某個方向（教學示範用）
func look_at_point(p: Vector3) -> void:
	if xr:
		return
	var d := p - head_pos()
	_yaw = atan2(-d.x, -d.z)
	_pitch = clampf(atan2(d.y, Vector2(d.x, d.z).length()), -1.0, 1.0)
	_apply_look()


## 同步觀看：跟著對方看的方向
func follow_look(yaw: float, pitch: float, k: float) -> void:
	if xr:
		return
	_yaw = lerp_angle(_yaw, yaw, k)
	_pitch = lerpf(_pitch, pitch, k)
	_apply_look()


func level_view() -> void:
	_pitch = 0.0
	if cam:
		_apply_look()


func _apply_look() -> void:
	rotation.y = _yaw
	cam.rotation.x = _pitch


func screen_point(p: Vector3) -> Vector2:
	if cam:
		return cam.unproject_position(p)
	return Vector2.ZERO


# ---------------------------------------------------------- 輸入（電腦）
func _unhandled_input(event: InputEvent) -> void:
	if xr:
		return
	if phone and _phone_input(event):
		return
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_RIGHT or mb.button_index == MOUSE_BUTTON_MIDDLE:
			_look_drag = mb.pressed
		elif mb.button_index == MOUSE_BUTTON_LEFT:
			if Eye.source == "mouse" and not frozen:
				_smooth_dir = -cam.project_ray_normal(mb.position)            # 滑鼠點下去的當下重新瞄準，快速移動後馬上點也不會點到舊目標
				_refresh_pointer(0.0)
			_set_press(mb.pressed)
		elif mb.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN] and mb.pressed:
			_wheel(1.0 if mb.button_index == MOUSE_BUTTON_WHEEL_UP else -1.0)
	elif event is InputEventMouseMotion and _look_drag and not frozen:
		var mm := event as InputEventMouseMotion
		_yaw -= mm.relative.x * 0.004
		_pitch = clampf(_pitch - mm.relative.y * 0.004, -1.2, 1.2)
		_apply_look()
	elif event is InputEventKey and event.pressed and not event.echo and not (App.main and App.main.typing()):
		match (event as InputEventKey).keycode:
			KEY_SPACE, KEY_ENTER:
				_click_once("key")
			KEY_HOME, KEY_ESCAPE:
				home_requested.emit()


## 手機：觸控。回傳 true＝已處理（不再當滑鼠事件）
func _phone_input(event: InputEvent) -> bool:
	if event is InputEventScreenTouch:
		var st := event as InputEventScreenTouch
		if st.pressed:
			_touches[st.index] = st.position
		else:
			_touches.erase(st.index)
		if _touches.size() >= 2 and not _two_finger:
			_two_finger = true               # 第二根手指放上來：改成轉頭，取消剛才的按下（不算點選）
			_cancel_press()
		elif _touches.is_empty():
			_two_finger = false
		if st.index == 0 and st.pressed and not _two_finger:
			_phone_pt = st.position
			_phone_t = 1.5
			_refresh_pointer(0.0)            # 先把「眼睛」移到手指的位置，再按下
		return false
	if event is InputEventScreenDrag:
		var sd := event as InputEventScreenDrag
		_touches[sd.index] = sd.position
		if _two_finger:
			if sd.index == 1 and not frozen:
				_yaw += sd.relative.x * 0.005
				_pitch = clampf(_pitch + sd.relative.y * 0.005, -1.2, 1.2)
				_apply_look()
			return true
		if sd.index == 0:
			_phone_pt = sd.position
			_phone_t = 1.5
		return false
	if (event is InputEventMouseButton or event is InputEventMouseMotion) and _two_finger:
		return true                          # 兩指轉頭時，第一根手指模擬出來的滑鼠不要拖曳東西
	if event is InputEventMouseButton and (event as InputEventMouseButton).pressed:
		# 手指按下時，模擬滑鼠的「按下」比觸控位置先到：先把「眼睛」移到手指的位置，再按下
		_phone_pt = (event as InputEventMouseButton).position
		_phone_t = 1.5
		_refresh_pointer(0.0)
	elif event is InputEventMouseMotion and not _touches.is_empty():
		_phone_pt = (event as InputEventMouseMotion).position
		_phone_t = 1.5
	return false


func _cancel_press() -> void:
	if not pressing:
		return
	pressing = false
	if App.main:
		App.main.on_press_end()
	if _press_panel:
		_press_panel.pointer_button(_press_panel.px_to_world(Vector2(-9999, -9999)), false)
		_press_panel = null
	_press_obj = null


func _set_away(on: bool) -> void:
	if away == on:
		return
	away = on
	print("XR_FOCUS ", not on)
	if not on:
		return
	_cancel_press()
	pinch_hand = ""
	for h in ["left", "right"]:
		_pinch[h] = false
		if hand_dots.has(h):
			hand_dots[h].visible = false
	laser.visible = false
	gaze_dot.visible = false
	pointer_hit = null
	_hover(null)


## 手心朝著自己的臉：這是 Quest 的系統手勢（叫出選單），不能當成捏合點選
func _system_pose(t: XRHandTracker, side: String) -> bool:
	var w := t.get_hand_joint_transform(XRHandTracker.HAND_JOINT_WRIST).origin
	var a := t.get_hand_joint_transform(XRHandTracker.HAND_JOINT_INDEX_FINGER_PHALANX_PROXIMAL).origin - w
	var b := t.get_hand_joint_transform(XRHandTracker.HAND_JOINT_PINKY_FINGER_PHALANX_PROXIMAL).origin - w
	var palm := (a.cross(b) if side == "right" else b.cross(a)).normalized()
	return palm.dot((xr_cam.transform.origin - w).normalized()) > 0.72


## 手機：陀螺儀＝轉頭（Godot 已依螢幕方向換成畫面座標：y＝往左右轉、x＝往上下仰）
func _phone_tilt(dt: float) -> void:
	if frozen or not bool(App.settings.get("phone_tilt", true)):
		return
	var g := Input.get_gyroscope()
	if g.length() < 0.015:
		return
	_yaw += g.y * dt
	_pitch = clampf(_pitch + g.x * dt, -1.2, 1.2)
	_apply_look()


func _wheel(amount: float) -> void:
	if pointer_hit and pointer_hit.panel:
		(pointer_hit.panel as Panel3D).scroll(pointer_hit.pos, amount)
	elif App.main:
		App.main.wheel(amount)


# ---------------------------------------------------------- 輸入（VR 手把）
func _on_btn(n: String, c: XRController3D, down: bool) -> void:
	if away:
		return
	_ctrl_active_t = 4.0
	if n == "trigger_click":
		_set_press(down)
	elif down and n in ["menu_button", "by_button"]:
		home_requested.emit()


# ---------------------------------------------------------- 視線
func gaze_ray(dt: float) -> Array:
	var o: Vector3
	var d: Vector3
	if xr:
		if eyes and eyes.get_has_tracking_data():
			o = eyes.global_position
			d = -eyes.global_transform.basis.z
			Eye.source = "eyes"
		else:
			o = xr_cam.global_position
			d = -xr_cam.global_transform.basis.z
			Eye.source = "head"
		if Eye.source != _last_src:
			_last_src = Eye.source
			print("GAZE_SOURCE ", Eye.source)
	else:
		var vp := get_viewport()
		var mp := vp.get_mouse_position()
		if phone:
			_phone_t -= dt
			if not _touches.is_empty() and not _two_finger:
				_phone_t = 1.5
			mp = _phone_pt if _phone_t > 0.0 else vp.get_visible_rect().size * 0.5
		var sp: Vector2
		if phone and not (App.main and App.main.tutor_on):
			Eye.source = "mouse"                 # 手機：手指／準心就是視線，不經過模擬眼動
			sp = mp
		else:
			sp = Eye.pc_point(mp, dt)
		Eye.screen_pos = sp
		o = cam.project_ray_origin(sp)
		d = cam.project_ray_normal(sp)
	# 校正偏移（眼動校正 App 算出）
	var off := App.gaze_offset()
	if off != Vector2.ZERO and Eye.source in ["eyes", "sim", "tobii"]:
		var up := Vector3.UP
		var rt := d.cross(up).normalized()
		d = d.rotated(up, deg_to_rad(-off.x)).rotated(rt, deg_to_rad(-off.y)).normalized()
	# 平滑（眼動資料有微小抖動）；滑鼠不平滑
	if Eye.source in ["eyes", "tobii", "head"]:
		var k := clampf(1.0 - float(App.settings.gaze_smooth) * 0.85, 0.08, 1.0)
		var big := _smooth_dir.angle_to(d) > deg_to_rad(6.0)       # 跳視：直接跟上
		_smooth_dir = d if big else _smooth_dir.slerp(d, clampf(k * dt * 60.0, 0.0, 1.0)).normalized()
		d = _smooth_dir
	else:
		_smooth_dir = d
	return [o, d]


## 回傳 {pos, normal, panel, obj} 或 null
func cast(ray: Array, dist := 30.0) -> Variant:
	var space := get_world_3d().direct_space_state
	var q := PhysicsRayQueryParameters3D.create(ray[0], ray[0] + ray[1] * dist, MASK)
	q.collide_with_areas = true
	q.collide_with_bodies = false
	var r := space.intersect_ray(q)
	if r.is_empty():
		return null
	var out := {"pos": r.position, "normal": r.normal, "panel": null, "obj": null}
	var c: Object = r.collider
	if c is Area3D and (c as Area3D).has_meta("panel"):
		out.panel = (c as Area3D).get_meta("panel")
	elif c is Area3D:
		out.obj = c
	return out


## 拖曳用的射線：有手把用手把雷射；電腦用滑鼠；其他用視線
func drag_ray() -> Array:
	if xr and _ctrl_active_t > 0.0 and right:
		return [right.global_position, -right.global_transform.basis.z]
	return [Eye.origin, Eye.dir]


## 捏著的那隻手的位置（拖曳時用手的移動量）；沒有回傳 null
func pinch_pos():
	if pinch_hand == "":
		return null
	var t := _hand(pinch_hand)
	if t == null:
		return null
	return origin.global_transform * t.get_hand_joint_transform(XRHandTracker.HAND_JOINT_INDEX_FINGER_TIP).origin


# ---------------------------------------------------------- 捏合
func _hand(side: String) -> XRHandTracker:
	var t = XRServer.get_tracker("/user/hand_tracker/" + side)
	if t is XRHandTracker and (t as XRHandTracker).has_tracking_data:
		return t
	return null


func _update_pinch() -> void:
	for side in ["left", "right"]:
		var t := _hand(side) if not hands_paused else null     # 暫停偵測雙手：當作看不到手
		var dot: MeshInstance3D = hand_dots.get(side)
		if t == null:
			if dot:
				dot.visible = false
			if _pinch[side]:
				_pinch[side] = false
				if pinch_hand == side:
					pinch_hand = ""
					_set_press(false)
			continue
		var a := t.get_hand_joint_transform(XRHandTracker.HAND_JOINT_THUMB_TIP).origin
		var b := t.get_hand_joint_transform(XRHandTracker.HAND_JOINT_INDEX_FINGER_TIP).origin
		var dist := a.distance_to(b)
		if dot:
			dot.visible = true
			dot.global_position = origin.global_transform * ((a + b) * 0.5)
			(dot.material_override as StandardMaterial3D).albedo_color = Ui.TEAL if dist < 0.025 else Color(1, 1, 1, 0.8)
		if not App.settings.click_pinch:
			continue
		if not _pinch[side] and dist < 0.018 and not _system_pose(t, side):
			_pinch[side] = true
			if pinch_hand == "":
				pinch_hand = side
				Snd.play("pinch", 0.5)
				_set_press(true)
		elif _pinch[side] and dist > 0.035:
			_pinch[side] = false
			if pinch_hand == side:
				pinch_hand = ""
				_set_press(false)


# ---------------------------------------------------------- 按下／放開
func _set_press(down: bool) -> void:
	if down == pressing:
		return
	pressing = down
	var hit = pointer_hit
	if down:
		if App.main and App.main.on_press_begin(hit):
			return
		if hit == null:
			return
		if hit.panel:
			_press_panel = hit.panel
			_press_panel.pointer_button(hit.pos, true)
		elif hit.obj:
			_press_obj = hit.obj
			if _press_obj.has_meta("on_press"):
				(_press_obj.get_meta("on_press") as Callable).call()
	else:
		if App.main:
			App.main.on_press_end()
		if _press_panel:
			var pos: Vector3 = hit.pos if hit and hit.panel == _press_panel else _press_panel.px_to_world(_press_panel.cursor)
			_press_panel.pointer_button(pos, false)
			_press_panel = null
		if _press_obj:
			if hit and hit.obj == _press_obj and _press_obj.has_meta("on_click") and is_instance_valid(_press_obj):
				Snd.play("click", 0.6)
				(_press_obj.get_meta("on_click") as Callable).call()
			_press_obj = null


func _click_once(_why: String) -> void:
	_set_press(true)
	_set_press(false)


# ---------------------------------------------------------- 每格
## 視窗比 16:9 窄（例如瀏覽器半邊）→ 固定水平視角，右邊的面板才不會被切掉
func _fit_view() -> void:
	var sz := Vector2(get_viewport().get_visible_rect().size)
	var asp := sz.x / maxf(sz.y, 1.0)
	cam.fov = 66.0 if asp >= 1.7 else rad_to_deg(2.0 * atan(tan(deg_to_rad(33.0)) * 1.7 / maxf(asp, 0.6)))


func _process(dt: float) -> void:
	if not xr and not phone:
		_fit_view()
	_ctrl_active_t = maxf(0.0, _ctrl_active_t - dt)
	if away:
		return
	if xr:
		_update_pinch()
		_thumbsticks(dt)
	elif not frozen:
		var turn := 0.0
		if Input.is_key_pressed(KEY_LEFT) or Input.is_key_pressed(KEY_A):
			turn += 1.0
		if Input.is_key_pressed(KEY_RIGHT) or Input.is_key_pressed(KEY_D):
			turn -= 1.0
		if turn != 0.0 and not (App.main and App.main.typing()):
			_yaw += turn * dt * 1.4
			_apply_look()
		if phone:
			_phone_tilt(dt)
	_refresh_pointer(dt)


## 算視線射線與落點、更新懸停與注視停留
func _refresh_pointer(dt: float) -> void:
	var ray := gaze_ray(dt)
	Eye.origin = ray[0]
	Eye.dir = ray[1]
	Eye.valid = true
	var pray := ray
	if xr and _ctrl_active_t > 0.0 and Eye.source != "eyes":
		pray = [right.global_position, -right.global_transform.basis.z]
	var hit = cast(pray)
	pointer_hit = hit
	Eye.hit = hit.pos if hit else pray[0] + pray[1] * 3.0
	_hover(hit)
	_dwell(hit, dt)
	gaze_dot.visible = hit != null and (App.settings.show_gaze or (App.main and App.main.tutor_on)) and (xr or Eye.source != "mouse") or (phone and hit != null and _phone_t <= 0.0)
	if hit:
		gaze_dot.global_position = hit.pos + hit.normal * 0.004
	laser.visible = xr and pray != ray
	if laser.visible:
		var end: Vector3 = hit.pos if hit else pray[0] + pray[1] * 3.0
		var l: float = (pray[0] as Vector3).distance_to(end)
		var dd: Vector3 = pray[1]
		laser.global_transform = Transform3D(Basis.looking_at(dd, Vector3.UP if absf(dd.y) < 0.99 else Vector3.FORWARD) * Basis(Vector3.RIGHT, PI / 2).scaled(Vector3(1, l, 1)), pray[0] + dd * l * 0.5)


func _thumbsticks(_dt: float) -> void:
	for c in [right, left]:
		if c == null:
			continue
		var v: Vector2 = c.get_vector2("primary")
		if v.length() > 0.2:
			_ctrl_active_t = 4.0
			if absf(v.y) > 0.3 and pointer_hit and pointer_hit.panel:
				(pointer_hit.panel as Panel3D).scroll(pointer_hit.pos, v.y * 0.25)
			elif absf(v.x) > 0.5 and App.main:
				App.main.wheel(-v.x * 0.08)


func _hover(hit) -> void:
	var panel: Panel3D = hit.panel if hit else null
	var obj: Area3D = hit.obj if hit else null
	if _hover_panel and _hover_panel != panel and _press_panel != _hover_panel and is_instance_valid(_hover_panel):
		_hover_panel.pointer_leave()
		_hover_panel.dwell = 0.0
	_hover_panel = panel
	if panel:
		panel.pointer_move(hit.pos)
	elif _press_panel and hit:
		_press_panel.pointer_move(hit.pos)
	if _hover_obj != obj:
		if _hover_obj and is_instance_valid(_hover_obj) and _hover_obj.has_meta("on_hover"):
			(_hover_obj.get_meta("on_hover") as Callable).call(false)
		_hover_obj = obj
		if obj and obj.has_meta("on_hover"):
			(obj.get_meta("on_hover") as Callable).call(true)
			Snd.play("hover", 0.25)


## 注視停留＝點一下（設定開啟時）
var _no_hands_t := 0.0
## 偵測雙手 使用／禁止：禁止時手在鏡頭前也不理會（不捏合、不切回），一律用注視停留、眨眼或手把
var hands_paused: bool:
	get:
		return not App.hands_allowed()
var hands_free := false           # 目前是否為「免手」模式（自動注視停留）


## 偵測不到雙手、也沒在用手把超過 3 秒 → 自動啟用注視停留（停留時間至少 1.5 秒，避免看著看著就誤點）
func _update_hands_free(dt: float) -> void:
	if not xr or not bool(App.settings.get("auto_dwell", true)):
		hands_free = false
		return
	if hands_paused:
		if not hands_free:
			hands_free = true
			print("HANDS_FREE true (paused)")
		return
	var any_hand := _hand("left") != null or _hand("right") != null or _ctrl_active_t > 0.0
	_no_hands_t = 0.0 if any_hand else _no_hands_t + dt
	# 進入：雙手都不見 3 秒；離開：真的捏一下手指或按手把（手只是晃進鏡頭不算，避免來回切換）
	var on := hands_free
	if not hands_free and _no_hands_t > 3.0:
		on = true
	elif hands_free and (pinch_hand != "" or _ctrl_active_t > 3.5):
		on = false
	if on != hands_free:
		hands_free = on
		print("HANDS_FREE ", on)
		if App.main and App.main.has_method("hands_free_changed"):
			App.main.hands_free_changed(on)


## 現在是不是用「注視停留」點選
func dwell_active() -> bool:
	return bool(App.settings.click_dwell) or hands_free


func set_far(far: float, near: float) -> void:
	for c in [xr_cam, cam]:
		if c:
			c.far = far
			c.near = near


## 飛行油門：手把搖桿上下、鍵盤 W/S（或上下鍵）
func throttle() -> float:
	if xr:
		var v: float = right.get_vector2("primary").y
		return v if absf(v) > 0.2 else 0.0
	var t := 0.0
	if Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP):
		t += 1.0
	if Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN):
		t -= 1.0
	return t


func lift() -> float:
	if xr:
		var v: float = left.get_vector2("primary").y
		return v if absf(v) > 0.2 else 0.0
	return (1.0 if Input.is_key_pressed(KEY_E) else 0.0) - (1.0 if Input.is_key_pressed(KEY_Q) else 0.0)


## 雙手同時捏住時兩手的距離（公尺）；沒有回傳 0
func two_pinch() -> float:
	if not xr or hands_paused or not (_pinch.left and _pinch.right):
		return 0.0
	var a := _hand("left")
	var b := _hand("right")
	if a == null or b == null:
		return 0.0
	return a.get_hand_joint_transform(XRHandTracker.HAND_JOINT_INDEX_FINGER_TIP).origin.distance_to(b.get_hand_joint_transform(XRHandTracker.HAND_JOINT_INDEX_FINGER_TIP).origin)


func dwell_time() -> float:
	var t := float(App.settings.dwell)
	return maxf(t, 1.5) if hands_free and not App.settings.click_dwell else t


func _dwell(hit, dt: float) -> void:
	_update_hands_free(dt)
	var on_pause_btn: bool = hit != null and App.main != null and hit.obj != null and (hit.obj == App.main.pause_area or hit.obj == App.main._pt_area)
	if not (App.settings.click_dwell or hands_free or on_pause_btn) or hit == null:
		_dwell_target = null
		_dwell_t = 0.0
		if _hover_panel:
			_hover_panel.dwell = 0.0
		return
	var target = null
	if hit.obj and (hit.obj as Area3D).has_meta("own_dwell"):
		_dwell_target = null               # 地球：自己計時（看著同一個地點才算）
		_dwell_t = 0.0
		return
	if hit.panel:
		target = (hit.panel as Panel3D).button_at((hit.panel as Panel3D).to_px(hit.pos))
	elif hit.obj and (hit.obj as Area3D).has_meta("on_click"):
		target = hit.obj
	if target != _dwell_target:
		# 眼球細微跳動：短暫滑出目標 0.3 秒內回來，進度不歸零
		if _dwell_target != null and is_instance_valid(_dwell_target) and _dwell_lost < 0.3:
			_dwell_lost += dt
			return
		_dwell_target = target
		_dwell_t = 0.0
	_dwell_lost = 0.0
	if target == null:
		if hit.panel:
			(hit.panel as Panel3D).dwell = 0.0
		return
	_dwell_t += dt
	var k := clampf(_dwell_t / dwell_time(), 0.0, 1.0)
	if hit.panel:
		(hit.panel as Panel3D).dwell = k
	elif App.main:
		App.main.show_dwell(hit.obj, k)
	if _dwell_t >= dwell_time():
		_dwell_t = -0.8
		if hit.panel:
			(hit.panel as Panel3D).click_px((target as Control).get_global_rect().get_center())
		else:
			Snd.play("click", 0.6)
			if App.main:
				App.main._drag_done_moved = false     # 注視停留不是拖曳：清掉上一次翻頁留下的「拖曳過」記號
			((hit.obj as Area3D).get_meta("on_click") as Callable).call()
