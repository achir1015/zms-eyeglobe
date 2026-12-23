extends Node
## 眼動資料中心（autoload「Eye」）：
## * Quest Pro：OpenXR 眼動注視（XR_EXT_eye_gaze_interaction，User 建立 /user/eyes_ext 追蹤器後交給這裡）
##   ＋臉部追蹤的閉眼程度（刻意眨眼＝點一下，可在設定開啟）
## * 電腦版：滑鼠（預設）、模擬眼動（虛擬測試範例：照真人眼動的跳視＋凝視抖動，跟著滑鼠或自動示範）、
##   「眼動鼠」Tobii 眼動儀（127.0.0.1:47961 遊戲連線，取得螢幕上的注視點）
## 所有 App 都從這裡讀視線：origin／dir（世界座標）、hit（落點）、source。

signal blinked                        # 刻意眨眼（閉眼 0.4～1.2 秒又睜開）

var origin := Vector3.ZERO
var dir := Vector3.FORWARD
var hit := Vector3.ZERO
var valid := false
var source := "mouse"                 # eyes 真實眼動、head 頭部方向、mouse 滑鼠、sim 模擬、tobii 眼動儀
var screen_pos := Vector2.ZERO        # 電腦版：視線在視窗上的位置（像素）
var tobii_state := "off"              # off／connecting／on／lost
var tobii_msg := ""
var demo_target = null                # 教學示範時，模擬眼動要看的螢幕位置（Vector2）；null＝跟著滑鼠

# 模擬眼動
var _sim := Vector2.ZERO
var _sim_goal := Vector2.ZERO
var _sim_hold := 0.0
var _sim_t := 0.0
# Tobii
var _tcp: StreamPeerTCP
var _buf := ""
var _tobii_pt := Vector2(-1, -1)
var _tobii_last := 0.0
var _tobii_retry := 0.0
# 眨眼
var _closed := false
var _closed_at := 0.0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS


func source_text() -> String:
	if source == "mouse" and App.phone:
		return "手指／中央準心（手機）"
	return {"eyes": "Quest Pro 眼動追蹤", "head": "頭部方向（沒有眼動資料）", "mouse": "滑鼠（電腦版）",
		"sim": "模擬眼動（虛擬測試範例）", "tobii": "Tobii 眼動儀（經由眼動鼠）"}.get(source, source)


## 電腦版：視線在視窗上的位置（滑鼠／模擬／Tobii）
func pc_point(mouse: Vector2, dt: float) -> Vector2:
	match str(App.settings.pc_gaze):
		"sim":
			source = "sim"
			return _simulate(mouse, dt)
		"tobii":
			_tobii_poll(dt)
			if tobii_state == "on" and _tobii_pt.x >= 0.0:
				source = "tobii"
				return _tobii_pt
			source = "mouse"
			return mouse
	source = "mouse"
	return mouse


## 模擬眼動：目標（滑鼠或教學示範點）附近跳視；凝視時有微小抖動與緩慢漂移；偶爾看別處
func _simulate(mouse: Vector2, dt: float) -> Vector2:
	_sim_t += dt
	var goal: Vector2 = demo_target if demo_target != null else mouse
	_sim_hold -= dt
	if _sim_hold <= 0.0 or _sim_goal.distance_to(goal) > 60.0:
		_sim_goal = goal + Vector2(randf_range(-14, 14), randf_range(-14, 14))
		_sim_hold = randf_range(0.2, 0.6)
	var d := _sim_goal - _sim
	if d.length() > 30.0:
		_sim += d * minf(1.0, dt * 22.0)          # 跳視：很快
	else:
		_sim += d * minf(1.0, dt * 5.0)           # 凝視：慢慢對準
	var jitter := Vector2(sin(_sim_t * 37.0) + sin(_sim_t * 23.0), cos(_sim_t * 31.0) + sin(_sim_t * 19.0)) * 2.2
	return _sim + jitter


# ---------------------------------------------------------- Tobii（眼動鼠遊戲連線）
func _tobii_poll(dt: float) -> void:
	if _tcp == null:
		_tobii_retry -= dt
		if _tobii_retry > 0.0:
			return
		_tobii_retry = 3.0
		_tcp = StreamPeerTCP.new()
		if _tcp.connect_to_host("127.0.0.1", 47961) != OK:
			_tcp = null
			tobii_state = "off"
			return
		tobii_state = "connecting"
	_tcp.poll()
	var st := _tcp.get_status()
	if st == StreamPeerTCP.STATUS_CONNECTING:
		return
	if st != StreamPeerTCP.STATUS_CONNECTED:
		_tcp = null
		tobii_state = "off"
		tobii_msg = "找不到眼動鼠：請先開啟「眼動鼠」並接上 Tobii 眼動儀"
		return
	if tobii_state == "connecting":
		tobii_state = "on"
		tobii_msg = "已連上眼動鼠"
		_send({"cmd": "hello", "name": App.APP_NAME})
		_send({"cmd": "game", "on": true})
	var n := _tcp.get_available_bytes()
	if n > 0:
		var r := _tcp.get_data(n)
		if r[0] == OK:
			_buf += (r[1] as PackedByteArray).get_string_from_utf8()
	while _buf.contains("\n"):
		var line := _buf.get_slice("\n", 0)
		_buf = _buf.substr(line.length() + 1)
		var d = JSON.parse_string(line)
		if typeof(d) != TYPE_DICTIONARY:
			continue
		if d.has("x"):
			# 眼動鼠給的是「所有螢幕左上為原點的物理像素」→ 換成本視窗內的座標
			var win := Vector2(DisplayServer.window_get_position())
			var wsize := Vector2(DisplayServer.window_get_size())
			var vsize := get_viewport().get_visible_rect().size
			var p := (Vector2(float(d.x), float(d.y)) - win) * vsize / wsize
			_tobii_pt = p
			_tobii_last = Time.get_ticks_msec() / 1000.0
		elif d.has("lost"):
			_tobii_pt = Vector2(-1, -1)
		elif d.get("ev", "") == "hello":
			tobii_msg = "已連上眼動鼠 %s（%s）" % [d.get("version", ""), d.get("source", "")]
	if Time.get_ticks_msec() / 1000.0 - _tobii_last > 1.0:
		_tobii_pt = Vector2(-1, -1)


func _send(d: Dictionary) -> void:
	if _tcp and _tcp.get_status() == StreamPeerTCP.STATUS_CONNECTED:
		_tcp.put_data((JSON.stringify(d) + "\n").to_utf8_buffer())


func stop_tobii() -> void:
	if _tcp:
		_send({"cmd": "game", "on": false})
		_tcp.disconnect_from_host()
		_tcp = null
	tobii_state = "off"


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST or what == NOTIFICATION_PREDELETE:
		stop_tobii()


# ---------------------------------------------------------- 刻意眨眼（Quest Pro 臉部追蹤）
func _face() -> XRFaceTracker:
	var ts: Dictionary = XRServer.get_trackers(XRServer.TRACKER_FACE)
	for k in ts:
		if ts[k] is XRFaceTracker:
			return ts[k]
	return null


func eye_closed_amount() -> float:
	var ft := _face()
	if ft == null:
		return -1.0
	var bs := ft.blend_shapes
	var l := XRFaceTracker.FT_EYE_CLOSED_LEFT
	var r := XRFaceTracker.FT_EYE_CLOSED_RIGHT
	if bs.size() <= maxi(l, r):
		return -1.0
	return (bs[l] + bs[r]) * 0.5


func _process(_dt: float) -> void:
	if not App.settings.click_blink:
		return
	var c := eye_closed_amount()
	if c < 0.0:
		return
	var now := Time.get_ticks_msec() / 1000.0
	if c > 0.7 and not _closed:
		_closed = true
		_closed_at = now
	elif c < 0.35 and _closed:
		_closed = false
		var held := now - _closed_at
		if held >= 0.4 and held <= 1.2:         # 一般眨眼約 0.1～0.3 秒，不會誤觸
			blinked.emit()
