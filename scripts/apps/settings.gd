extends AppPage
## 設定：點選方式（捏合／注視停留／刻意眨眼）、停留時間、視線平滑、注視回饋、電腦版眼動來源、通透模式與偵測雙手、音量、語音字幕、教學。

var box: VBoxContainer
var _tobii_lbl: Label


func _ready() -> void:
	title("設定", "")
	var sc := Ui.scroll(body)
	box = Ui.vbox(sc, 12)
	_build()


func _sec(t: String) -> void:
	Ui.label(box, t, 28, Ui.TEAL)


func _slider(t: String, key: String, lo: float, hi: float, step: float, fmt: String) -> void:
	var h := Ui.hbox(box, 14)
	Ui.label(h, t, 26).custom_minimum_size = Vector2(300, 0)
	var s := HSlider.new()
	s.min_value = lo
	s.max_value = hi
	s.step = step
	s.value = float(App.settings[key])
	s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	s.custom_minimum_size = Vector2(0, 50)
	h.add_child(s)
	var l := Ui.label(h, fmt % s.value, 26)
	l.custom_minimum_size = Vector2(110, 0)
	s.value_changed.connect(func(v):
		App.settings[key] = v
		l.text = fmt % v
		App.save())


func _tog(t: String, key: String) -> void:
	Ui.toggle(box, t, bool(App.settings[key]), func(on): App.settings[key] = on; App.save(), 26)


func _build() -> void:
	_sec("通透模式／偵測雙手")
	add_switches(box, _rebuild)
	_sec("點選方式（可同時打開）")
	_tog("捏合手指（拇指碰食指）／手把板機", "click_pinch")
	_tog("注視停留（看著不動就點）", "click_dwell")
	_tog("刻意眨眼（閉眼約半秒再張開，需 Quest Pro 臉部追蹤）", "click_blink")
	_tog("沒偵測到手時自動改用注視停留（完全不用手也能操作）", "auto_dwell")
	_slider("停留時間", "dwell", 0.5, 2.5, 0.1, "%.1f 秒")
	_sec("視線")
	_slider("視線平滑（越大越穩但越慢）", "gaze_smooth", 0.0, 0.9, 0.05, "%.2f")
	_tog("注視回饋（看著的按鈕會放大發亮）", "hover_fx")
	_tog("顯示視線光點", "show_gaze")
	_tog("視線牽引（看地球邊緣，地球自動轉過來）", "gaze_turn")
	Ui.toggle(box, "顯示國界線", bool(App.settings.borders), func(on): App.settings.borders = on; App.save(); App.main.world.globe.set_borders(on), 26)
	if not App.xr:
		_sec("電腦版的「眼睛」")
		var h := Ui.hbox(box, 10)
		for m in [["mouse", "滑鼠"], ["sim", "模擬眼動（示範）"], ["tobii", "Tobii 眼動儀（眼動鼠）"]]:
			var b := Ui.button(h, m[1], _pc.bind(m[0]), 24)
			b.modulate = Color(1, 1, 1) if App.settings.pc_gaze == m[0] else Color(1, 1, 1, 0.5)
		_tobii_lbl = Ui.label(box, "", 22, Ui.MUTED, true)
	_sec("聲音")
	_slider("音效音量", "volume", 0.0, 1.0, 0.05, "%.2f")
	_tog("語音教學（真人語音）", "voice_on")
	_tog("字幕", "subtitles")
	_sec("其他")
	var h2 := Ui.hbox(box, 10)
	Ui.button(h2, "重新播放語音教學", func(): App.main.start_tutorial(), 24, Ui.WARM)
	Ui.button(h2, "重設各 App 語音簡介", func(): App.settings.app_intro = {}; App.save(); Snd.play("click"), 24)
	Ui.button(h2, "主畫面轉回正前方", func(): App.main.launcher.recenter(), 24)


## 「通透模式 使用／禁止」「偵測雙手 使用／禁止」：設定頁與環境頁共用
static func add_switches(parent: Control, done: Callable) -> void:
	var pt: bool = App.main.env.is_passthrough()
	_switch(parent, "通透模式", "看得到真實房間，地球浮在您的房間裡。" if App.xr else "只有戴上頭盔時有作用；電腦版與線上版沒有鏡頭透視。", pt, App.pass_allowed(), not App.xr, func(on):
		if on != App.main.env.is_passthrough():
			App.main.toggle_passthrough()
		done.call())
	_switch(parent, "偵測雙手", "用拇指和食指捏合點選。禁止後，手怎麼動都不會誤觸，改用注視停留點選。", bool(App.settings.hands_on), App.level("HAND") >= 1, false, func(on):
		App.settings.hands_on = on
		App.save()
		App.main._refresh_pause()
		App.main.hands_note()
		done.call())


static func _switch(parent: Control, t: String, note: String, on: bool, allowed: bool, dis: bool, cb: Callable) -> void:
	var c := Ui.boxed(parent, Ui.CARD, 16)
	var h := Ui.hbox(c, 12)
	var l := Ui.label(h, t, 30)
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for v in [true, false]:
		var b := Ui.button(h, "使用" if v else "禁止", cb.bind(v), 28, (Ui.OK if v else Ui.BAD) if on == v and allowed else Color(-1, 0, 0))
		b.custom_minimum_size = Vector2(150, 70)
		b.disabled = dis or not allowed
	Ui.label(c, note if allowed else "管理員沒有開放這項功能給目前的帳號。", 21, Ui.MUTED, true)


func refresh_perms() -> void:
	_rebuild()


func _rebuild() -> void:
	Ui.clear(box)
	_build()


func _pc(m: String) -> void:
	App.settings.pc_gaze = m
	App.save()
	if m != "tobii":
		Eye.stop_tobii()
	Ui.clear(box)
	_build()


func _process(_dt: float) -> void:
	if _tobii_lbl:
		_tobii_lbl.text = "目前：%s%s" % [Eye.source_text(), "　" + Eye.tobii_msg if App.settings.pc_gaze == "tobii" else "　（Tobii 需先開「眼動鼠」並打開遊戲連線，本程式連 127.0.0.1:47961）"]
