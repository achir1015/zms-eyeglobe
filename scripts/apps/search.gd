extends WorldPage
## 眼動查詢：中英文輸入地名、地址或人物，地球飛過去，還能降落看實景。

var _q := ""
var _qlbl: Label
var _msg: Label
var _box: VBoxContainer
var _busy := false
var _sel := {}


func _ready() -> void:
	title("眼動查詢", "")
	_qlbl = Label.new()
	var b := big(body, "輸入地名、地址或人物", _ask, Ui.BLUE, 36, 104)
	_qlbl = Ui.label(body, "可以輸入中文或英文，例如：台北101、中山北路二段、愛因斯坦、Paris", 24, Ui.MUTED, true)
	b.name = "Ask"
	var h := Ui.hbox(body, 10)
	big(h, "線上查地址", _online.bind("address"), Color(-1, 0, 0), 30, 84)
	big(h, "線上查人物", _online.bind("person"), Color(-1, 0, 0), 30, 84)
	_msg = Ui.label(body, "", 24, Ui.WARM, true)
	var sc := Ui.scroll(body)
	_box = Ui.vbox(sc, 10)
	_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	land_bar(body)
	Ui.label(body, "線上查詢會把輸入的文字送到 OpenStreetMap（地址）或維基百科（人物），請不要輸入私人資料。", 19, Ui.MUTED, true)


func start() -> void:
	_ask()


func scene_name() -> String:
	return "眼動查詢"


func _ask() -> void:
	if world.mode != "globe":
		world.to_globe()
	App.main.ask_text("輸入地名、地址或人物", "", run)


## 查詢：先查離線資料，沒有就自動上網查
func run(q: String) -> void:
	_q = q
	_qlbl.text = "查詢：" + q
	if world.mode != "globe":
		world.to_globe()
	var items := Lookup.local(q, 6)
	_show(items)
	if items.is_empty():
		_msg.text = "內建資料沒有「%s」，正在上網查…" % q
		await _online("address")
		if _box.get_child_count() == 0:
			await _online("person")
	else:
		_msg.text = "找到 %d 筆內建資料" % items.size()
		_choose(items[0])


func _online(kind: String) -> void:
	if _busy:
		return
	if _q == "":
		_msg.text = "請先輸入要查詢的文字。"
		return
	_busy = true
	_msg.text = "正在查詢…"
	var r := {}
	if kind == "address":
		r = await Lookup.address(_q)
	else:
		r = await Lookup.person(_q)
	_busy = false
	if not is_inside_tree():
		return
	_msg.text = str(r.error)
	if not r.items.is_empty():
		_msg.text = "%s 找到 %d 筆" % ["OpenStreetMap" if kind == "address" else "維基百科", r.items.size()]
		_show(r.items)
		_choose(r.items[0])


func _show(items: Array) -> void:
	Ui.clear(_box)
	for it in items:
		var tag: String = {"place": "名勝", "person": "人物", "city": "城市", "address": "地址"}.get(it.kind, "")
		var b := big(_box, "［%s］%s　%s" % [tag, it.title, it.sub], _choose.bind(it), Color(-1, 0, 0), 27, 84)
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT


func _choose(it: Dictionary) -> void:
	_sel = it
	if world.mode != "globe":
		world.to_globe()
	world.globe.pin("sel", it.lat, it.lon, it.title)
	world.globe.fly_to(it.lat, it.lon, 2.6)
	App.record("search", "查詢：" + str(it.title), 1, 1)
	Ui.clear(_box)
	var c := Ui.boxed(_box, Ui.CARD, 18)
	var h := Ui.hbox(c, 16)
	var v := Ui.vbox(h, 4)
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	Ui.label(v, it.title, 34, Ui.WARM, true)
	var p = it.ref
	var detail := str(it.sub)
	if it.kind == "person" and typeof(p) == TYPE_DICTIONARY:
		detail = "%s\n%s" % [Lookup.years(p), str(p.get("bio", ""))]
	elif it.kind == "place" and typeof(p) == TYPE_DICTIONARY:
		detail = "%s\n%s" % [p.en, p.get("fact", "")]
	Ui.label(v, detail + "\n" + Geo.ll_text(it.lat, it.lon), 23, Ui.INK, true)
	big(_box, "降落看實景", _land, Ui.OK, 36, 100)
	if it.kind == "person" and typeof(p) == TYPE_DICTIONARY:
		var t: Texture2D = await Lookup.portrait(p)
		if t and is_instance_valid(h):
			var r := TextureRect.new()
			r.texture = t
			r.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			r.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			r.custom_minimum_size = Vector2(190, 240)
			h.add_child(r)
			h.move_child(r, 0)


func _land() -> void:
	if world.city.loading or _sel.is_empty():
		return
	await world.land(_sel.lat, _sel.lon, float(_sel.span), _sel.title, _sel.ref if _sel.kind == "person" else {})


func sync_text() -> String:
	return "眼動查詢\n%s\n%s" % [_q, str(_sel.get("title", ""))]
