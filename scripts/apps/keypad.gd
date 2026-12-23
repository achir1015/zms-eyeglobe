class_name Keypad
extends VBoxContainer
## VR 裡用的大數字鍵盤（PIN 碼、伺服器位址）：手把雷射或眼控都好按。

signal submitted(text: String)
signal cancelled

var value := ""
var secret := true
var max_len := 6
var allow_dot := false
var _disp: Label


static func make(parent: Node, p_title: String, p_secret := true, p_dot := false, p_max := 6) -> Keypad:
	var k := Keypad.new()
	k.secret = p_secret
	k.allow_dot = p_dot
	k.max_len = p_max
	k.add_theme_constant_override("separation", 10)
	parent.add_child(k)
	k._build(p_title)
	return k


func _build(p_title: String) -> void:
	Ui.label(self, p_title, 28, Ui.INK, true)
	var box := PanelContainer.new()
	box.add_theme_stylebox_override("panel", Ui.card(Color(0.93, 0.96, 0.95), 10, 12))
	add_child(box)
	_disp = Ui.label(box, "", 44, Ui.TEAL)
	_disp.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var g := GridContainer.new()
	g.columns = 3
	g.add_theme_constant_override("h_separation", 10)
	g.add_theme_constant_override("v_separation", 10)
	add_child(g)
	var keys := ["1", "2", "3", "4", "5", "6", "7", "8", "9", "." if allow_dot else "清除", "0", "←"]
	for t in keys:
		var b := Ui.button(g, t, _key.bind(t), 40, Color(0.3, 0.38, 0.45) if t in ["清除", "←", "."] else Color(-1, 0, 0))
		b.custom_minimum_size = Vector2(150, 84)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var h := Ui.hbox(self, 10)
	Ui.button(h, "取消", func(): cancelled.emit(), 30, Color(0.45, 0.48, 0.5)).size_flags_horizontal = Control.SIZE_EXPAND_FILL
	Ui.button(h, "確定", func(): submitted.emit(value), 30, Ui.OK).size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_refresh()


func _key(t: String) -> void:
	Snd.play("click")
	match t:
		"←": value = value.substr(0, maxi(0, value.length() - 1))
		"清除": value = ""
		_:
			if value.length() < max_len:
				value += t
	_refresh()


func set_value(v: String) -> void:
	value = v
	_refresh()


func _refresh() -> void:
	if value == "":
		_disp.text = "＿"
	else:
		_disp.text = "● ".repeat(value.length()).strip_edges() if secret else value
