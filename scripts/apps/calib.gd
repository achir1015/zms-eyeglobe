extends AppPage
## 眼動校正：依序注視 9 個點（每點先縮小提示 1.2 秒，再取樣 0.8 秒），算出每點的角度誤差與整體偏移。
## 「套用修正」後，之後所有 App 的視線都會扣掉這個偏移（每位使用者各自記住）。
## 電腦版可按「模擬示範」：用模擬眼動（虛擬測試範例）自動看完 9 個點。

const PTS := [Vector2(0.5, 0.5), Vector2(0.1, 0.12), Vector2(0.5, 0.12), Vector2(0.9, 0.12), Vector2(0.9, 0.5),
	Vector2(0.9, 0.88), Vector2(0.5, 0.88), Vector2(0.1, 0.88), Vector2(0.1, 0.5)]

var canvas: Control
var info: Label
var bar: HBoxContainer
var state := "idle"         # idle／run／done
var idx := 0
var t := 0.0
var samples: Array = []     # 每點 [誤差度數陣列, yaw 差, pitch 差]
var results: Array = []     # 每點 {err, dyaw, dpitch}
var bias := Vector2.ZERO
var _old_off = null
var _demo := false
var _prev_gaze := ""


func _ready() -> void:
	title("眼動校正", "請依序注視出現的圓點，直到它變成綠色。頭不要動，只動眼睛。")
	canvas = _Canvas.new()
	canvas.app = self
	canvas.size_flags_vertical = Control.SIZE_EXPAND_FILL
	canvas.mouse_filter = Control.MOUSE_FILTER_IGNORE
	body.add_child(canvas)
	info = Ui.label(body, "", 26, Ui.MUTED, true)
	bar = Ui.hbox(body, 12)
	_buttons()


func _buttons() -> void:
	Ui.clear(bar)
	if state == "run":
		Ui.button(bar, "停止", stop, 28)
		return
	Ui.button(bar, "開始校正（9 點）", func(): start(false), 28, Ui.BLUE)
	if not App.xr:
		Ui.button(bar, "模擬示範（自動看）", func(): start(true), 28)
	if state == "done":
		Ui.button(bar, "套用修正", apply_fix, 28, Ui.OK)
	if App.gaze_offset() != Vector2.ZERO:
		Ui.button(bar, "清除修正", func():
			App.settings.gaze_offset.erase(App.settings.user)
			App.save()
			_say("已清除 %s 的校正修正。" % App.user_name()), 28)
	var off := App.gaze_offset()
	_say("目前眼睛：%s。%s" % [Eye.source_text(), "已套用修正：水平 %.2f°、垂直 %.2f°" % [off.x, off.y] if off != Vector2.ZERO else "尚未套用修正。"] if state == "idle" else info.text)


func _say(s: String) -> void:
	info.text = s


func start(demo: bool) -> void:
	_demo = demo
	if demo:
		_prev_gaze = str(App.settings.pc_gaze)
		App.settings.pc_gaze = "sim"
	_old_off = App.settings.gaze_offset.get(App.settings.user)
	App.settings.gaze_offset.erase(App.settings.user)    # 校正時不套用舊的修正，量到的才是原始誤差
	state = "run"
	idx = 0
	t = 0.0
	samples = []
	results = []
	for i in PTS.size():
		samples.append([[], [], []])
	Snd.play("chime")
	_buttons()


func stop() -> void:
	if _old_off != null:
		App.settings.gaze_offset[App.settings.user] = _old_off
	_end_demo()
	state = "idle"
	_buttons()


func _end_demo() -> void:
	if _demo:
		App.settings.pc_gaze = _prev_gaze
		Eye.demo_target = null
		_demo = false


func target_px(i: int) -> Vector2:
	var m := Vector2(70, 70)
	return m + PTS[i] * (canvas.size - m * 2)


func _process(dt: float) -> void:
	if state != "run":
		return
	t += dt
	var tp := target_px(idx)
	if _demo and App.main:
		Eye.demo_target = App.main.user.screen_point(world_of(canvas, tp))
	if t > 1.2:
		var tw := world_of(canvas, tp)
		var to := (tw - Eye.origin).normalized()
		var g := Eye.dir
		var s: Array = samples[idx]
		s[0].append(rad_to_deg(g.angle_to(to)))
		s[1].append(rad_to_deg(wrapf(atan2(-g.x, -g.z) - atan2(-to.x, -to.z), -PI, PI)))
		s[2].append(rad_to_deg(asin(clampf(g.y, -1, 1)) - asin(clampf(to.y, -1, 1))))
	if t > 2.0:
		var s: Array = samples[idx]
		var e := _median(s[0])
		results.append({"err": e, "dyaw": _median(s[1]), "dpitch": _median(s[2])})
		Snd.play("pop", 0.6)
		idx += 1
		t = 0.0
		if idx >= PTS.size():
			_finish()
	canvas.queue_redraw()


func _median(a: Array) -> float:
	if a.is_empty():
		return 0.0
	var b := a.duplicate()
	b.sort()
	return float(b[b.size() / 2])


func _finish() -> void:
	state = "done"
	_end_demo()
	if _old_off != null:
		App.settings.gaze_offset[App.settings.user] = _old_off
	var errs := results.map(func(r): return float(r.err))
	var mean := 0.0
	var mx := 0.0
	bias = Vector2.ZERO
	for r in results:
		mean += float(r.err)
		mx = maxf(mx, float(r.err))
		bias += Vector2(float(r.dyaw), float(r.dpitch))
	mean /= results.size()
	bias /= results.size()
	var after := 0.0
	for r in results:
		after += Vector2(float(r.dyaw) - bias.x, float(r.dpitch) - bias.y).length()
	after /= results.size()
	App.add_calib(PTS.size(), mean, mx, Eye.source, errs.map(func(e): return snappedf(e, 0.01)))
	Snd.play("success")
	var grade := "非常準" if mean < 1.0 else ("準確" if mean < 2.0 else ("尚可" if mean < 3.5 else "偏差較大，建議重新戴好頭盔再校正"))
	_say("完成！平均誤差 %.2f°（%s），最大 %.2f°。整體偏移：水平 %.2f°、垂直 %.2f°；套用修正後預估誤差約 %.2f°。紀錄已儲存%s。" % [
		mean, grade, mx, bias.x, bias.y, after, "並上傳伺服器" if Net.is_online() and App.server_user() else "在本機"])
	_buttons()
	canvas.queue_redraw()


func apply_fix() -> void:
	App.settings.gaze_offset[App.settings.user] = [snappedf(bias.x, 0.01), snappedf(bias.y, 0.01)]
	App.save()
	Snd.play("success")
	_say("已套用修正（水平 %.2f°、垂直 %.2f°）。之後 %s 的視線會自動校正。" % [bias.x, bias.y, App.user_name()])


## 測試：模擬示範跑完並回報平均誤差
func demo_run() -> String:
	start(true)
	while state == "run":
		await get_tree().process_frame
	return info.text


func on_close() -> void:
	if state == "run":
		stop()


class _Canvas:
	extends Control
	var app

	func _draw() -> void:
		draw_rect(Rect2(Vector2.ZERO, size), Color(0, 0, 0, 0.25), true)
		if app.state == "run":
			var p: Vector2 = app.target_px(app.idx)
			var k := clampf(app.t / 1.2, 0.0, 1.0)
			var r := lerpf(46.0, 14.0, k)
			draw_circle(p, r + 8, Color(1, 1, 1, 0.15))
			draw_circle(p, r, Color(1, 1, 1) if app.t < 1.2 else Ui.OK)
			draw_circle(p, 5, Color(0.1, 0.1, 0.1))
			if app.t > 1.2:
				draw_arc(p, r + 14, -PI / 2, -PI / 2 + TAU * clampf((app.t - 1.2) / 0.8, 0, 1), 40, Ui.OK, 6)
			var g: Vector2 = app.gaze_in(self)
			if g.x >= 0 and App.settings.show_gaze:
				draw_arc(g, 18, 0, TAU, 24, Ui.WARM, 3)
		for i in app.results.size():
			var p: Vector2 = app.target_px(i)
			var e: float = app.results[i].err
			var c := Ui.OK if e < 1.5 else (Ui.WARM if e < 3.0 else Ui.BAD)
			# 誤差圓：半徑依角度誤差放大顯示
			draw_arc(p, 10 + e * 14.0, 0, TAU, 32, c, 4)
			draw_circle(p, 6, c)
			draw_string(get_theme_default_font(), p + Vector2(18, -14), "%.1f°" % e, HORIZONTAL_ALIGNMENT_LEFT, -1, 26, Color.WHITE)
		if app.state == "idle" and app.results.is_empty():
			for i in app.PTS.size():
				draw_circle(app.target_px(i), 8, Color(1, 1, 1, 0.3))
