extends WorldPage
## 自由探索：看哪裡、地球就轉到哪裡；選一個點，降落看真實地形與建物。

const JUMP := [["台灣", 23.7, 121.0, 3.2], ["亞洲", 30.0, 100.0, 1.2], ["歐洲", 48.0, 12.0, 1.8], ["非洲", 4.0, 20.0, 1.2], ["北美", 40.0, -98.0, 1.3], ["南美", -15.0, -60.0, 1.2], ["大洋洲", -25.0, 138.0, 1.4]]

var _name: Label
var _sub: Label
var _go: Button
var _sel := {}


func _ready() -> void:
	title("自由探索", "看地球邊緣，地球會自動轉過去；看著一個地方點一下就選定。")
	var c := Ui.boxed(body, Ui.CARD, 20)
	_name = Ui.label(c, "還沒選地點", 36, Ui.WARM, true)
	_sub = Ui.label(c, "看著地球上想去的地方，捏一下或停住視線。", 25, Ui.INK, true)
	_sub.custom_minimum_size = Vector2(0, 150)
	_go = big(body, "降落看實景", _land, Ui.OK, 38, 108)
	_go.disabled = true
	land_bar(body)
	Ui.label(body, "快速前往", 24, Ui.TEAL)
	var g := GridContainer.new()
	g.columns = 4
	body.add_child(g)
	for j in JUMP:
		big(g, j[0], func(): _jump(j), Color(-1, 0, 0), 28, 80)
	big(g, "隨機名勝", _random, Ui.BLUE, 28, 80)


func start() -> void:
	world.globe.picked.connect(_picked)
	world.globe.fly_to(23.7, 121.0, 1.25, 1.6)


func scene_name() -> String:
	return "自由探索"


func on_close() -> void:
	super.on_close()
	if world.globe.picked.is_connected(_picked):
		world.globe.picked.disconnect(_picked)


func _jump(j: Array) -> void:
	if world.mode != "globe":
		world.to_globe()
	world.globe.fly_to(j[1], j[2], j[3])


func _random() -> void:
	var p: Dictionary = Lookup.all_places().pick_random()
	if world.mode != "globe":
		world.to_globe()
	select(p.lat, p.lon, p)
	world.globe.fly_to(p.lat, p.lon, 2.6)


func _picked(la: float, lo: float) -> void:
	# 靠近題庫名勝就自動對準
	var near := {}
	var best := 260.0 / world.globe.zoom
	for p in Lookup.all_places():
		var d := Geo.km(la, lo, p.lat, p.lon)
		if d < best:
			best = d
			near = p
	if near.is_empty():
		select(la, lo, {})
	else:
		select(near.lat, near.lon, near)


func select(la: float, lo: float, p: Dictionary) -> void:
	if p.is_empty():
		_sel = {"lat": la, "lon": lo, "span": 3000.0 if Geo.in_taiwan(la, lo) else 6000.0, "title": Lookup.near_text(la, lo)}
		_sub.text = Geo.ll_text(la, lo)
	else:
		_sel = {"lat": la, "lon": lo, "span": float(p.span), "title": str(p.zh)}
		_sub.text = "%s\n%s" % [p.en, p.get("fact", "")]
	_name.text = _sel.title
	_go.disabled = false
	world.globe.pin("sel", la, lo, _sel.title)


func _land() -> void:
	if _sel.is_empty() or world.city.loading:
		return
	if world.mode != "globe":
		world.to_globe()
	if await world.land(_sel.lat, _sel.lon, _sel.span, _sel.title):
		App.record("explore", "降落：" + str(_sel.title), 1, 1)


func sync_text() -> String:
	return "自由探索\n%s\n%s" % [_name.text, _sub.text]
