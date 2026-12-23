class_name WorldPage
extends AppPage
## 會用到地球的 App 共用：進出地球、沙盤／置身現場的操作列、大按鈕、給同步觀看者看的文字。

var world: World:
	get:
		return App.main.world
var _bar: VBoxContainer
var _bar_mode := "?"
var _bar_going := false


func _init() -> void:
	super._init()
	add_theme_stylebox_override("panel", Ui.page_style(28, Color(0.09, 0.10, 0.125, 0.985)))


func on_open() -> void:
	world.enter()
	start()


func start() -> void:
	pass


func scene_name() -> String:
	return "地球"


func on_close() -> void:
	App.main.close_keys()
	world.save_heat(scene_name())


## 同步給觀看者的文字
func sync_text() -> String:
	return ""


func big(p: Node, t: String, cb: Callable, color := Color(-1, 0, 0), size := 34, h := 92) -> Button:
	var b := Ui.button(p, t, cb, size, color)
	b.custom_minimum_size = Vector2(0, h)
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.clip_text = true
	return b


## 地圖操作列：依目前是地球、沙盤、置身現場換按鈕
func land_bar(p: Node) -> void:
	_bar = Ui.vbox(p, 10)
	_bar_mode = "?"


func _bar_refresh() -> void:
	if _bar == null or not is_instance_valid(_bar):
		return
	var m := world.mode
	if world.city.loading:
		m = "loading"
	if m == _bar_mode and world.city.going == _bar_going:
		return
	_bar_mode = m
	_bar_going = world.city.going
	Ui.clear(_bar)
	var a := Ui.hbox(_bar, 10)
	match m:
		"globe":
			big(a, "＋ 拉近", func(): world.globe.fly_to(world.globe.lat, world.globe.lon, world.globe.zoom * 1.9, 0.7), Color(-1, 0, 0), 30, 84)
			big(a, "－ 拉遠", func(): world.globe.fly_to(world.globe.lat, world.globe.lon, world.globe.zoom / 1.9, 0.7), Color(-1, 0, 0), 30, 84)
		"loading":
			big(a, "取消下載", world.to_globe, Color(-1, 0, 0), 30, 84)
		"table":
			big(a, "置身現場（飛行）", world.to_fly, Ui.OK, 32, 92)
			big(a, "回到地球", world.to_globe, Color(-1, 0, 0), 32, 92)
			var b := Ui.hbox(_bar, 10)
			big(b, "◀ 轉", func(): world.city.turn(-45.0), Color(-1, 0, 0), 30, 84)
			big(b, "轉 ▶", func(): world.city.turn(45.0), Color(-1, 0, 0), 30, 84)
			big(b, "放大", func(): world.city.size_by(1.25), Color(-1, 0, 0), 30, 84)
			big(b, "縮小", func(): world.city.size_by(0.8), Color(-1, 0, 0), 30, 84)
		"fly":
			big(a, "■ 停下" if _bar_going else "▶ 前進（看哪裡飛哪裡）", func(): world.city.going = not world.city.going, Ui.WARM if _bar_going else Ui.OK, 32, 100)
			var b := Ui.hbox(_bar, 10)
			big(b, "▲ 升高", func(): world.city.nudge(1.0), Color(-1, 0, 0), 30, 84)
			big(b, "▼ 降低", func(): world.city.nudge(-1.0), Color(-1, 0, 0), 30, 84)
			big(b, "沙盤", world.to_table, Color(-1, 0, 0), 30, 84)
			big(b, "地球", world.to_globe, Color(-1, 0, 0), 30, 84)


func _process(_dt: float) -> void:
	_bar_refresh()
