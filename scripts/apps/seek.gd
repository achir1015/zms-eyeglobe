extends WorldPage
## 定點尋蹤（主遊戲）：讀線索 → 用眼睛在地球上找出地點 → 看航線與距離 → 降落看實景。每局 5 題。

const ROUNDS := 5

var _st := "menu"                       # menu、play、result、end
var _qs: Array = []
var _i := 0
var _q := {}
var _clue := 1
var _t := 0.0
var _score := 0
var _last := 0
var _guess = null
var _cd := -1.0                         # 自動確認倒數
var _cd_btn: Button
var _head: Label
var _dist := 0.0


func _ready() -> void:
	_menu()


func start() -> void:
	world.globe.picked.connect(_picked)
	world.globe.fly_to(20.0, 121.0, 1.0, 1.4)


func scene_name() -> String:
	return "定點尋蹤"


func on_close() -> void:
	super.on_close()
	if world.globe.picked.is_connected(_picked):
		world.globe.picked.disconnect(_picked)


func _reset() -> void:
	Ui.clear(body)
	_bar = null
	_cd_btn = null
	_head = null


func _menu() -> void:
	_st = "menu"
	_reset()
	title("定點尋蹤", "依線索用眼睛在地球上找出地點，越近分數越高。每局 5 題，最多 3 條線索。")
	Ui.label(body, "出題範圍", 26, Ui.TEAL)
	var h := Ui.hbox(body, 10)
	for r in [["world", "全世界"], ["tw", "台灣"]]:
		big(h, r[1], func(): App.settings.region = r[0]; App.save(); _menu(), Ui.TEAL if App.settings.region == r[0] else Color(-1, 0, 0), 34, 96)
	big(body, "開始追蹤", _begin, Ui.OK, 42, 130)
	Ui.label(body, "你的最佳成績：%d 分" % App.best_of("seek_" + str(App.settings.region)), 28, Ui.WARM)
	Ui.label(body, "怎麼玩\n1. 讀線索，想想在哪裡。\n2. 看地球邊緣，地球會自動轉過去。\n3. 看著答案的位置，捏一下或停住視線。\n4. 三秒後自動確定；想改就再選別的地方。", 25, Ui.INK, true)


func _begin() -> void:
	var tw: bool = App.settings.region == "tw"
	_qs = Lookup.all_places().filter(func(p): return Geo.in_taiwan(p.lat, p.lon) == tw or (not tw and Geo.in_taiwan(p.lat, p.lon) and randf() < 0.2))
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
	_clue = 1
	_t = 0.0
	_guess = null
	_cd = -1.0
	_st = "play"
	if world.mode != "globe":
		world.to_globe()
	world.globe.clear_pins()
	world.globe.show_names = false
	world.globe.pick_enabled = true
	if App.settings.region == "tw":
		world.globe.fly_to(23.7, 121.0, world.globe.zoom_max() if world.globe.zoom_max() < 6.0 else 6.0, 1.2)
	else:
		world.globe.fly_to(20.0, world.globe.lon, 1.0, 1.0)
	_draw_play()


func _draw_play() -> void:
	_reset()
	var h := Ui.hbox(body, 10)
	Ui.label(h, "第 %d／%d 題" % [_i + 1, _qs.size()], 32, Ui.TEAL)
	Ui.spacer(h)
	_head = Ui.label(h, "", 28, Ui.WARM)
	for k in _clue:
		var c := Ui.boxed(body, Ui.CARD, 16)
		Ui.label(c, "線索 %d" % (k + 1), 22, Ui.TEAL)
		Ui.label(c, _q.clues[k], 30, Ui.INK, true)
	if _clue < 3:
		big(body, "再給一條線索（－150 分）", func(): _clue += 1; _draw_play(), Color(-1, 0, 0), 30, 88)
	Ui.spacer(body)
	if _guess != null:
		_cd_btn = big(body, "確定這裡", _confirm, Ui.OK, 38, 110)
	else:
		Ui.label(body, "看著地球上你認為的位置，捏一下或停住視線。", 26, Ui.MUTED, true)
	land_bar(body)


func _picked(la: float, lo: float) -> void:
	if _st != "play":
		return
	_guess = Vector2(la, lo)
	_cd = 3.5
	world.globe.pin("guess", la, lo, "你選的位置", Color(0.3, 0.7, 1.0))
	_draw_play()


func _confirm() -> void:
	if _st != "play" or _guess == null:
		return
	_st = "result"
	_cd = -1.0
	_dist = Geo.km(_guess.x, _guess.y, _q.lat, _q.lon)
	var scale := 60.0 if App.settings.region == "tw" else 1500.0
	var base := 1000.0 * exp(-maxf(0.0, _dist - scale * 0.03) / scale)
	var bonus := 100.0 * clampf(1.0 - _t / 60.0, 0.0, 1.0) if base > 400.0 else 0.0
	_last = maxi(0, int(round(base + bonus - 150.0 * (_clue - 1))))
	_score += _last
	App.record("seek", "定點尋蹤：%s（差 %s）" % [_q.zh, Geo.km_text(_dist)], _last, 1100)
	Snd.play("success" if _last >= 500 else "pop", 0.7)
	world.globe.show_names = true
	world.globe.pin("ans", _q.lat, _q.lon, _q.zh)
	world.globe.arc(_guess.x, _guess.y, _q.lat, _q.lon)
	world.globe.fly_to(_q.lat, _q.lon, maxf(1.0, minf(3.0, 3000.0 / maxf(_dist, 100.0))))
	_draw_result()


func _draw_result() -> void:
	_reset()
	Ui.label(body, "答案：" + str(_q.zh), 40, Ui.WARM, true)
	Ui.label(body, _q.en, 25, Ui.MUTED, true)
	var h := Ui.hbox(body, 16)
	Ui.label(h, "＋%d 分" % _last, 44, Ui.OK if _last >= 500 else Ui.INK)
	Ui.label(h, "距離 %s" % Geo.km_text(_dist), 28).size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var c := Ui.boxed(body, Ui.CARD, 18)
	Ui.label(c, _q.get("fact", ""), 28, Ui.INK, true)
	Ui.label(body, "目前總分 %d" % _score, 28, Ui.TEAL)
	Ui.spacer(body)
	big(body, "降落看實景", func(): if not world.city.loading: world.land(_q.lat, _q.lon, float(_q.span), _q.zh), Ui.BLUE, 36, 100)
	big(body, "下一題" if _i + 1 < _qs.size() else "看總成績", func(): _i += 1; _next(), Ui.OK, 38, 110)
	land_bar(body)


func _end() -> void:
	_st = "end"
	if world.mode != "globe":
		world.to_globe()
	world.globe.clear_pins()
	var kind := "seek_" + str(App.settings.region)
	var nb := App.best(kind, _score)
	App.record("seek_total", "定點尋蹤 總成績", _score, _qs.size() * 1100)
	Snd.play("success")
	_reset()
	title("追蹤完成", "")
	Ui.label(body, "%d 分" % _score, 90, Ui.WARM)
	var r := float(_score) / (_qs.size() * 1000.0)
	Ui.label(body, "稱號：" + ("蒼穹之眼" if r >= 0.85 else ("環球領航員" if r >= 0.6 else ("實境追蹤者" if r >= 0.35 else "見習探險家"))), 38, Ui.TEAL)
	Ui.label(body, "刷新個人最佳！" if nb else "個人最佳 %d 分" % App.best_of(kind), 30)
	Ui.spacer(body)
	big(body, "再玩一局", _begin, Ui.OK, 40, 120)
	big(body, "回選單", _menu, Color(-1, 0, 0), 32, 90)


func _process(dt: float) -> void:
	super._process(dt)
	if _st != "play":
		return
	_t += dt
	if _head:
		_head.text = "%d 秒　總分 %d" % [int(_t), _score]
	if _cd > 0.0:
		_cd -= dt
		if _cd_btn:
			_cd_btn.text = "確定這裡（%d）" % ceili(_cd)
		if _cd <= 0.0:
			_confirm()


func sync_text() -> String:
	match _st:
		"play": return "定點尋蹤　第 %d 題　總分 %d\n%s" % [_i + 1, _score, "\n".join(PackedStringArray((_q.clues as Array).slice(0, _clue)))]
		"result": return "答案：%s\n距離 %s　＋%d 分　總分 %d\n%s" % [_q.zh, Geo.km_text(_dist), _last, _score, _q.get("fact", "")]
		"end": return "定點尋蹤完成　總分 %d" % _score
	return "定點尋蹤"


## 測試：自動玩一局，回傳總分
func demo_play() -> String:
	_begin()
	while _st != "end":
		_picked(_q.lat + 1.0, _q.lon + 1.0)
		_confirm()
		await get_tree().create_timer(0.3).timeout
		_i += 1
		_next()
	return "score %d" % _score
