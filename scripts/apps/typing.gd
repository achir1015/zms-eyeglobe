extends WorldPage
## 解碼密語：看中文打英文、看英文打中文；打對了地球就飛到那裡。練習眼控輸入，也學地名。

const ROUNDS := 5

var _st := "menu"
var _dir := "zh"                        # zh＝看英文打中文、en＝看中文打英文
var _qs: Array = []
var _i := 0
var _q := {}
var _hint := 0
var _miss := 0
var _t := 0.0
var _score := 0
var _last := 0
var _head: Label


func _ready() -> void:
	_menu()


func scene_name() -> String:
	return "解碼密語"


func _reset() -> void:
	Ui.clear(body)
	_bar = null
	_head = null


func _menu() -> void:
	_st = "menu"
	_reset()
	App.main.close_keys.call_deferred()
	title("解碼密語", "解開密語，把地名用另一種語言打出來，地球就會帶你飛過去。")
	big(body, "看英文，打中文", _begin.bind("zh"), Ui.OK, 40, 124)
	big(body, "看中文，打英文", _begin.bind("en"), Ui.BLUE, 40, 124)
	Ui.label(body, "最佳成績　打中文 %d 分　打英文 %d 分" % [App.best_of("typing_zh"), App.best_of("typing_en")], 27, Ui.WARM, true)
	Ui.label(body, "眼控輸入小技巧\n・注音不用打聲調，也可以只打每個字的第一個音，例如 ㄊㄅ 就會出現台北。\n・英文打兩個字母，就會列出可能的地名。\n・電腦版可以直接用鍵盤打字。", 25, Ui.INK, true)


func _begin(d: String) -> void:
	_dir = d
	_qs = []
	for c in Lookup.cities:
		var zh := str(c[0])
		var en := str(c[1])
		if float(c[6]) >= 2.0 and zh.length() <= 4 and en.length() <= 10 and not Geo.in_taiwan(c[4], c[5]):
			_qs.append({"zh": zh, "en": en, "lat": c[4], "lon": c[5], "span": 5000, "sub": c[2]})
	for p in Lookup.all_places():
		if str(p.zh).length() <= 5 and str(p.en).length() <= 14:
			_qs.append({"zh": p.zh, "en": p.en, "lat": p.lat, "lon": p.lon, "span": p.span, "sub": "名勝"})
	_qs.shuffle()
	_qs = _qs.slice(0, ROUNDS)
	_i = 0
	_score = 0
	_next()


func _next() -> void:
	if _i >= _qs.size():
		_end()
		return
	_q = _qs[_i]
	_hint = 0
	_miss = 0
	_t = 0.0
	_st = "play"
	if world.mode != "globe":
		world.to_globe()
	world.globe.pick_enabled = false
	_page_draw()
	_ask()


func _ask() -> void:
	App.main.ask_text("「%s」的%s是？" % [_q.en if _dir == "zh" else _q.zh, "中文" if _dir == "zh" else "英文"], "", _check, _dir)


func _page_draw(msg := "") -> void:
	_reset()
	var h := Ui.hbox(body, 10)
	Ui.label(h, "第 %d／%d 題" % [_i + 1, _qs.size()], 32, Ui.TEAL)
	Ui.spacer(h)
	_head = Ui.label(h, "", 28, Ui.WARM)
	var c := Ui.boxed(body, Ui.CARD, 26)
	Ui.label(c, "請打出%s" % ("中文" if _dir == "zh" else "英文"), 24, Ui.MUTED)
	Ui.label(c, _q.en if _dir == "zh" else _q.zh, 58, Ui.WARM, true)
	Ui.label(c, _q.sub, 24, Ui.MUTED)
	if _hint > 0:
		var a: String = _q.zh if _dir == "zh" else _q.en
		var s := ""
		for k in a.length():
			s += a[k] if k < _hint or a[k] == " " else "○"
		Ui.label(body, "提示：" + s, 36, Ui.TEAL, true)
	if msg != "":
		Ui.label(body, msg, 28, Ui.BAD, true)
	Ui.spacer(body)
	big(body, "輸入答案", _ask, Ui.OK, 36, 100)
	var h2 := Ui.hbox(body, 10)
	big(h2, "提示一個字（－40）", func(): _hint += 1; _page_draw(), Color(-1, 0, 0), 28, 84)
	big(h2, "跳過", _skip, Color(-1, 0, 0), 28, 84)


func _check(t: String) -> void:
	if _st != "play":
		return
	if Lookup.norm(t) != Lookup.norm(_q.zh if _dir == "zh" else _q.en):
		_miss += 1
		Snd.play("fail", 0.6)
		_page_draw("「%s」不對，再試一次。" % t)
		_ask()
		return
	_last = maxi(20, 200 - 40 * _hint - 20 * _miss + int(100.0 * clampf(1.0 - _t / 90.0, 0.0, 1.0)))
	_finish(true)


func _skip() -> void:
	_last = 0
	_finish(false)


func _finish(ok: bool) -> void:
	_st = "result"
	App.main.close_keys()
	_score += _last
	App.record("typing", "解碼密語：%s %s" % [_q.zh, _q.en], _last, 300)
	Snd.play("success" if ok else "pop", 0.7)
	world.globe.clear_pins()
	world.globe.pin("ans", _q.lat, _q.lon, "%s %s" % [_q.zh, _q.en])
	world.globe.fly_to(_q.lat, _q.lon, 2.0)
	_reset()
	Ui.label(body, "解開了！＋%d 分" % _last if ok else "答案揭曉", 44, Ui.OK if ok else Ui.WARM)
	Ui.label(body, "%s\n%s" % [_q.zh, _q.en], 48, Ui.WARM, true)
	Ui.label(body, "總分 %d" % _score, 28, Ui.TEAL)
	Ui.spacer(body)
	big(body, "降落看實景", func(): if not world.city.loading: world.land(_q.lat, _q.lon, float(_q.span), _q.zh), Ui.BLUE, 34, 92)
	big(body, "下一題" if _i + 1 < _qs.size() else "看總成績", func(): _i += 1; _next(), Ui.OK, 36, 100)
	land_bar(body)


func _end() -> void:
	_st = "end"
	App.main.close_keys()
	if world.mode != "globe":
		world.to_globe()
	var kind := "typing_" + _dir
	var nb := App.best(kind, _score)
	App.record("typing_total", "解碼密語 總成績", _score, _qs.size() * 300)
	Snd.play("success")
	_reset()
	title("密語全部解開", "")
	Ui.label(body, "%d 分" % _score, 90, Ui.WARM)
	Ui.label(body, "刷新個人最佳！" if nb else "個人最佳 %d 分" % App.best_of(kind), 30)
	Ui.spacer(body)
	big(body, "再玩一局", func(): _begin(_dir), Ui.OK, 40, 120)
	big(body, "回選單", _menu, Color(-1, 0, 0), 32, 90)


func _process(dt: float) -> void:
	super._process(dt)
	if _st == "play":
		_t += dt
		if _head:
			_head.text = "%d 秒　總分 %d" % [int(_t), _score]


func sync_text() -> String:
	match _st:
		"play": return "解碼密語　第 %d 題　總分 %d\n「%s」的%s是？" % [_i + 1, _score, _q.en if _dir == "zh" else _q.zh, "中文" if _dir == "zh" else "英文"]
		"result": return "%s　%s\n總分 %d" % [_q.zh, _q.en, _score]
		"end": return "解碼密語完成　總分 %d" % _score
	return "解碼密語"


func demo_play() -> String:
	_begin("en")
	while _st != "end":
		_check(_q.en)
		await get_tree().create_timer(0.3).timeout
		_i += 1
		_next()
	return "score %d" % _score
