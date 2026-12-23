class_name EyeKeys
extends PanelContainer
## 眼控鍵盤：看著按鍵、捏一下（或停留）就輸入。注音（免聲調、可只打字首）、英文、數字三種。
## 電腦版可直接用實體鍵盤（畫面下方輸入列），線上版可用瀏覽器的輸入視窗打中文。

signal submitted(text: String)
signal changed(text: String)

const ZH := ["ㄅㄆㄇㄈㄉㄊㄋㄌㄍㄎㄏ", "ㄐㄑㄒㄓㄔㄕㄖㄗㄘㄙ", "ㄧㄨㄩㄚㄛㄜㄝㄞㄟㄠㄡ", "ㄢㄣㄤㄥㄦ"]
const EN := ["QWERTYUIOP", "ASDFGHJKL", "ZXCVBNM"]
const NUM := ["1234567890", "-,.號巷弄樓段路街"]

var mode := "zh"
var text := ""
var buf := ""
var prompt := ""
var upper := false
var _line: Label
var _hint: Label
var _cand: HBoxContainer
var _rows: VBoxContainer
var _page := 0
var _list: Array = []


func _init() -> void:
	add_theme_stylebox_override("panel", Ui.page_style(22))


func _ready() -> void:
	var v := Ui.vbox(self, 10)
	var top := Ui.hbox(v, 12)
	var box := PanelContainer.new()
	box.add_theme_stylebox_override("panel", Ui.card(Color(0, 0, 0, 0.45), 18, 12))
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(box)
	_line = Ui.label(box, "", 40)
	_line.clip_text = true
	_btn(top, "刪字", _back, 40, 110)
	_btn(top, "清除", func(): set_text(""), 30, 130)
	_btn(top, "送出", _submit, 34, 210, Ui.OK)
	_btn(top, "×", func(): App.main.close_keys(), 32, 90)
	_hint = Ui.label(v, "", 22, Ui.MUTED)
	_cand = Ui.hbox(v, 8)
	_cand.custom_minimum_size = Vector2(0, 84)
	_rows = Ui.vbox(v, 10)
	_rows.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_build()
	_refresh()


func _btn(p: Node, t: String, cb: Callable, size := 40, w := 0, color := Color(-1, 0, 0)) -> Button:
	var b := Ui.button(p, t, cb, size, color)
	b.custom_minimum_size = Vector2(w, 84)
	if w == 0:
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.size_flags_stretch_ratio = 1.0
		b.clip_text = true
	return b


func _build() -> void:
	Ui.clear(_rows)
	var rows: Array = {"zh": ZH, "en": EN, "num": NUM}[mode]
	for i in rows.size():
		var h := Ui.hbox(_rows, 8)
		h.size_flags_vertical = Control.SIZE_EXPAND_FILL
		for ch in str(rows[i]):
			var c := ch if mode != "en" or upper else ch.to_lower()
			_btn(h, c, _key.bind(c))
		if i == rows.size() - 1:
			_modes(h)
	if mode == "num":
		_modes(Ui.hbox(_rows, 8))


func _modes(h: HBoxContainer) -> void:
	if mode == "en":
		_btn(h, "⇧", func(): upper = not upper; _build(), 34, 100, Ui.BLUE if upper else Color(-1, 0, 0))
	_btn(h, "空白", _key.bind(" "), 28, 150)
	for m in [["zh", "注音"], ["en", "英文"], ["num", "數字"]]:
		if m[0] != mode:
			_btn(h, m[1], set_mode.bind(m[0]), 30, 150, Ui.BLUE)
	if Tiles.web:
		_btn(h, "用鍵盤打字", web_prompt, 28, 230, Ui.WARM)


func set_mode(m: String) -> void:
	mode = m
	buf = ""
	if _rows:
		_build()
		_refresh()


func open(p_prompt: String, init: String, m: String) -> void:
	prompt = p_prompt
	text = init
	buf = ""
	set_mode(m)


func set_text(t: String) -> void:
	text = t
	buf = ""
	_refresh()
	changed.emit(text)


func _key(c: String) -> void:
	if mode == "zh" and c != " ":
		buf += c
	elif mode == "zh" and buf != "":
		if not _list.is_empty():
			_take(0)
		return
	else:
		text += c
		changed.emit(text)
	_page = 0
	_refresh()


func _back() -> void:
	if buf != "":
		buf = buf.left(-1)
	elif text != "":
		text = text.left(-1)
		changed.emit(text)
	_page = 0
	_refresh()


func _take(i: int) -> void:
	if i >= _list.size():
		return
	var it: Array = _list[i]
	if int(it[1]) < 0:
		text = it[0]
	else:
		text += str(it[0])
		buf = buf.substr(int(it[1]))
	_page = 0
	_refresh()
	changed.emit(text)


func _submit() -> void:
	if buf != "" and not _list.is_empty():
		_take(0)
	if text.strip_edges() != "":
		submitted.emit(text.strip_edges())


func web_prompt() -> void:
	var r = JavaScriptBridge.eval("prompt(%s, %s)" % [JSON.stringify(prompt), JSON.stringify(text)], true)
	if r != null and str(r).strip_edges() != "":
		set_text(str(r))
		_submit()


func _refresh() -> void:
	if _line == null:
		return
	_line.text = text + (("［" + buf + "］") if buf != "" else "") + "▏"
	_hint.text = prompt + ("　・注音不用打聲調，也可以只打每個字的第一個音" if mode == "zh" else "")
	Ui.clear(_cand)
	_list = Ime.zh(buf) if mode == "zh" else (Ime.en(text) if mode == "en" else [])
	if _list.is_empty():
		return
	# 依文字長度決定這一頁放幾個
	var i := _page
	var w := 0
	if _page > 0:
		_btn(_cand, "◀", func(): _page = maxi(0, _page - 8); _refresh(), 30, 90)
	while i < _list.size():
		var t := str(_list[i][0])
		var cw := 70 + (t.length() * (40 if mode == "zh" else 22))
		if w + cw > 1180:
			break
		var b := _btn(_cand, t, _take.bind(i), 38 if mode == "zh" else 30, cw, Ui.TEAL if i == 0 else Color(-1, 0, 0))
		b.add_theme_color_override("font_color", Color(0.02, 0.08, 0.1) if i == 0 else Color.WHITE)
		w += cw + 8
		i += 1
	if i < _list.size():
		var n := i
		_btn(_cand, "▶", func(): _page = n; _refresh(), 30, 90)
