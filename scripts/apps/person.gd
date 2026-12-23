extends WorldPage
## 人物尋蹤：從線索猜出歷史人物（四選一），再用眼睛在地球上找出出生地。每局 5 位。

const ROUNDS := 5

var _st := "menu"                       # menu、who、where、result、end
var _qs: Array = []
var _i := 0
var _p := {}
var _opts: Array = []
var _wrong: Array = []
var _clue := 1
var _score := 0
var _who := 0
var _where := 0
var _guess = null
var _dist := 0.0
var _cd := -1.0
var _cd_btn: Button


func _ready() -> void:
	_menu()


func start() -> void:
	world.globe.picked.connect(_picked)


func scene_name() -> String:
	return "人物尋蹤"


func on_close() -> void:
	super.on_close()
	if world.globe.picked.is_connected(_picked):
		world.globe.picked.disconnect(_picked)


func _reset() -> void:
	Ui.clear(body)
	_bar = null
	_cd_btn = null


func _menu() -> void:
	_st = "menu"
	_reset()
	title("人物尋蹤", "從線索猜出歷史人物，再到地球上找出他們的出生地。")
	big(body, "開始尋蹤", _begin, Ui.OK, 42, 130)
	Ui.label(body, "你的最佳成績：%d 分" % App.best_of("person"), 28, Ui.WARM)
	Ui.label(body, "每位人物兩關\n第一關：看線索，從四個名字選一個（最高 500 分）。\n第二關：在地球上找出出生地（最高 500 分）。\n答完可以降落到出生地，看看那裡現在的樣子。", 26, Ui.INK, true)


func _begin() -> void:
	_qs = Lookup.people.duplicate()
	_qs.shuffle()
	_qs = _qs.slice(0, ROUNDS)
	_i = 0
	_score = 0
	_next()


func _next() -> void:
	if _i >= _qs.size():
		_end()
		return
	_p = _qs[_i]
	_clue = 1
	_who = 0
	_where = 0
	_guess = null
	_wrong = []
	var others := Lookup.people.filter(func(x): return x.id != _p.id)
	others.shuffle()
	_opts = others.slice(0, 3)
	_opts.append(_p)
	_opts.shuffle()
	_st = "who"
	if world.mode != "globe":
		world.to_globe()
	world.globe.clear_pins()
	world.globe.pick_enabled = false
	_draw_who()


func _draw_who() -> void:
	_reset()
	Ui.label(body, "第 %d／%d 位　這是誰？" % [_i + 1, _qs.size()], 34, Ui.TEAL)
	for k in _clue:
		var c := Ui.boxed(body, Ui.CARD, 14)
		Ui.label(c, _p.clues[k], 28, Ui.INK, true)
	if _clue < 3:
		big(body, "再給一條線索（－100 分）", func(): _clue += 1; _draw_who(), Color(-1, 0, 0), 28, 80)
	Ui.spacer(body)
	for o in _opts:
		var b := big(body, o.zh, _answer.bind(o), Color(-1, 0, 0), 34, 92)
		b.disabled = o.id in _wrong


func _answer(o: Dictionary) -> void:
	if o.id != _p.id:
		_wrong.append(o.id)
		Snd.play("fail", 0.6)
		_draw_who()
		return
	_who = maxi(0, 500 - 100 * (_clue - 1) - 150 * _wrong.size())
	Snd.play("success", 0.7)
	_st = "where"
	world.globe.pick_enabled = true
	world.globe.show_names = true
	world.globe.fly_to(25.0, world.globe.lon, 1.0, 0.8)
	_draw_where()


func _draw_where() -> void:
	_reset()
	Ui.label(body, "答對了！%s" % _p.zh, 40, Ui.WARM, true)
	Ui.label(body, "%s　%s　＋%d 分" % [_p.en, Lookup.years(_p), _who], 25, Ui.MUTED, true)
	_portrait(body)
	Ui.label(body, "第二關：在地球上找出出生地，看著那裡捏一下或停住視線。", 30, Ui.INK, true)
	Ui.spacer(body)
	if _guess != null:
		_cd_btn = big(body, "確定這裡", _confirm, Ui.OK, 38, 110)
	land_bar(body)


func _portrait(p: Node) -> void:
	var r := TextureRect.new()
	r.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	r.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	r.custom_minimum_size = Vector2(0, 300)
	p.add_child(r)
	var t: Texture2D = await Lookup.portrait(_p)
	if t and is_instance_valid(r):
		r.texture = t


func _picked(la: float, lo: float) -> void:
	if _st != "where":
		return
	_guess = Vector2(la, lo)
	_cd = 3.5
	world.globe.pin("guess", la, lo, "你選的位置", Color(0.3, 0.7, 1.0))
	if _cd_btn == null:
		_draw_where()


func _confirm() -> void:
	if _st != "where" or _guess == null:
		return
	_st = "result"
	_cd = -1.0
	_dist = Geo.km(_guess.x, _guess.y, _p.lat, _p.lon)
	_where = int(round(500.0 * exp(-maxf(0.0, _dist - 50.0) / 1500.0)))
	_score += _who + _where
	App.record("person", "人物尋蹤：%s（差 %s）" % [_p.zh, Geo.km_text(_dist)], _who + _where, 1000)
	Snd.play("success" if _where > 250 else "pop", 0.7)
	world.globe.pin("ans", _p.lat, _p.lon, "%s\n%s 出生地" % [_p.place, _p.zh])
	world.globe.arc(_guess.x, _guess.y, _p.lat, _p.lon)
	world.globe.fly_to(_p.lat, _p.lon, 1.8)
	_reset()
	Ui.label(body, "%s 出生於 %s" % [_p.zh, _p.place], 36, Ui.WARM, true)
	Ui.label(body, "距離 %s　人物 %d ＋ 地點 %d 分　總分 %d" % [Geo.km_text(_dist), _who, _where, _score], 26, Ui.OK, true)
	_portrait(body)
	Ui.label(body, _p.bio, 26, Ui.INK, true)
	Ui.spacer(body)
	big(body, "降落到出生地", func(): if not world.city.loading: world.land(_p.lat, _p.lon, 3200.0, _p.place, _p), Ui.BLUE, 34, 92)
	big(body, "下一位" if _i + 1 < _qs.size() else "看總成績", func(): _i += 1; _next(), Ui.OK, 36, 100)
	land_bar(body)


func _end() -> void:
	_st = "end"
	if world.mode != "globe":
		world.to_globe()
	world.globe.clear_pins()
	var nb := App.best("person", _score)
	App.record("person_total", "人物尋蹤 總成績", _score, _qs.size() * 1000)
	Snd.play("success")
	_reset()
	title("尋蹤完成", "")
	Ui.label(body, "%d 分" % _score, 90, Ui.WARM)
	Ui.label(body, "刷新個人最佳！" if nb else "個人最佳 %d 分" % App.best_of("person"), 30)
	Ui.spacer(body)
	big(body, "再玩一局", _begin, Ui.OK, 40, 120)
	big(body, "回選單", _menu, Color(-1, 0, 0), 32, 90)


func _process(dt: float) -> void:
	super._process(dt)
	if _st == "where" and _cd > 0.0:
		_cd -= dt
		if _cd_btn:
			_cd_btn.text = "確定這裡（%d）" % ceili(_cd)
		if _cd <= 0.0:
			_confirm()


func sync_text() -> String:
	match _st:
		"who": return "人物尋蹤　第 %d 位　總分 %d\n%s" % [_i + 1, _score, "\n".join(PackedStringArray((_p.clues as Array).slice(0, _clue)))]
		"where": return "%s 在哪裡出生？" % _p.zh
		"result": return "%s 出生於 %s\n總分 %d" % [_p.zh, _p.place, _score]
		"end": return "人物尋蹤完成　總分 %d" % _score
	return "人物尋蹤"


func demo_play() -> String:
	_begin()
	while _st != "end":
		_answer(_p)
		_picked(_p.lat + 1.0, _p.lon + 1.0)
		_confirm()
		await get_tree().create_timer(0.3).timeout
		_i += 1
		_next()
	return "score %d" % _score
