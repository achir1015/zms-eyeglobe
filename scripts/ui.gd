class_name Ui
## 空間介面的「玻璃」主題：半透明深色毛玻璃底、白字、膠囊形按鈕；看著（注視）時按鈕變亮。
## 大字、高對比，戴頭盔也看得清楚。也提供建介面的小工具。

const INK := Color(1, 1, 1)
const MUTED := Color(1, 1, 1, 0.62)
const GLASS := Color(0.14, 0.15, 0.17, 0.95)        # 視窗底色
const CARD := Color(1, 1, 1, 0.08)                  # 視窗內的區塊
const BTN := Color(1, 1, 1, 0.14)
const BTN_HOVER := Color(1, 1, 1, 0.32)
const BTN_DOWN := Color(1, 1, 1, 0.45)
const TEAL := Color(0.28, 0.86, 0.8)
const BLUE := Color(0.35, 0.62, 1.0)
const OK := Color(0.32, 0.85, 0.48)
const BAD := Color(1.0, 0.42, 0.4)
const WARM := Color(1.0, 0.72, 0.3)
const BG := Color(0, 0, 0, 0)

static var _theme: Theme


static func theme() -> Theme:
	if _theme:
		return _theme
	var t := Theme.new()
	t.default_font = load("res://assets/fonts/ui_font.tres")
	t.default_font_size = 30
	t.set_stylebox("panel", "PanelContainer", StyleBoxEmpty.new())
	t.set_stylebox("panel", "Panel", StyleBoxEmpty.new())
	var nb := _sb(BTN, 40)
	nb.content_margin_left = 26
	nb.content_margin_right = 26
	nb.content_margin_top = 12
	nb.content_margin_bottom = 12
	var hb := nb.duplicate() as StyleBoxFlat
	hb.bg_color = BTN_HOVER
	hb.shadow_color = Color(1, 1, 1, 0.25)
	hb.shadow_size = 10
	var pb := nb.duplicate() as StyleBoxFlat
	pb.bg_color = BTN_DOWN
	var db := nb.duplicate() as StyleBoxFlat
	db.bg_color = Color(1, 1, 1, 0.05)
	t.set_stylebox("normal", "Button", nb)
	t.set_stylebox("hover", "Button", hb)
	t.set_stylebox("pressed", "Button", pb)
	t.set_stylebox("hover_pressed", "Button", pb)
	t.set_stylebox("disabled", "Button", db)
	t.set_stylebox("focus", "Button", StyleBoxEmpty.new())
	for s in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color", "font_hover_pressed_color"]:
		t.set_color(s, "Button", Color.WHITE)
	t.set_color("font_disabled_color", "Button", Color(1, 1, 1, 0.35))
	t.set_color("font_color", "Label", INK)
	t.set_constant("separation", "VBoxContainer", 12)
	t.set_constant("separation", "HBoxContainer", 12)
	t.set_constant("h_separation", "GridContainer", 12)
	t.set_constant("v_separation", "GridContainer", 12)
	var le := _sb(Color(0, 0, 0, 0.35), 14)
	le.content_margin_left = 16
	le.content_margin_right = 16
	t.set_stylebox("normal", "LineEdit", le)
	t.set_stylebox("focus", "LineEdit", le)
	t.set_color("font_color", "LineEdit", INK)
	t.set_stylebox("normal", "TextEdit", le)
	t.set_stylebox("focus", "TextEdit", le)
	t.set_color("font_color", "TextEdit", INK)
	var sbg := _sb(Color(1, 1, 1, 0.08), 8)
	sbg.content_margin_left = 8
	sbg.content_margin_right = 8
	t.set_stylebox("scroll", "VScrollBar", sbg)
	t.set_stylebox("grabber", "VScrollBar", _sb(Color(1, 1, 1, 0.35), 8))
	t.set_stylebox("grabber_highlight", "VScrollBar", _sb(Color(1, 1, 1, 0.6), 8))
	t.set_stylebox("grabber_pressed", "VScrollBar", _sb(Color(1, 1, 1, 0.7), 8))
	t.set_stylebox("background", "ProgressBar", _sb(Color(1, 1, 1, 0.12), 12))
	t.set_stylebox("fill", "ProgressBar", _sb(TEAL, 12))
	t.set_color("font_color", "ProgressBar", INK)
	var sl := _sb(Color(1, 1, 1, 0.18), 10)
	sl.content_margin_top = 10
	sl.content_margin_bottom = 10
	t.set_stylebox("slider", "HSlider", sl)
	t.set_stylebox("grabber_area", "HSlider", _sb(Color(1, 1, 1, 0.9), 10))
	t.set_stylebox("grabber_area_highlight", "HSlider", _sb(Color.WHITE, 10))
	t.set_icon("grabber", "HSlider", _dot(34, Color.WHITE))
	t.set_icon("grabber_highlight", "HSlider", _dot(40, Color.WHITE))
	_theme = t
	return t


static func _dot(d: int, c: Color) -> ImageTexture:
	var img := Image.create(d, d, false, Image.FORMAT_RGBA8)
	var r := d / 2.0
	for y in d:
		for x in d:
			var dist := Vector2(x + 0.5 - r, y + 0.5 - r).length()
			img.set_pixel(x, y, Color(c.r, c.g, c.b, clampf(r - dist, 0.0, 1.0)))
	return ImageTexture.create_from_image(img)


static func _sb(c: Color, r: int) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = c
	s.corner_radius_top_left = r
	s.corner_radius_top_right = r
	s.corner_radius_bottom_left = r
	s.corner_radius_bottom_right = r
	s.anti_aliasing = true
	return s


static func card(c := CARD, r := 24, pad := 20) -> StyleBoxFlat:
	var s := _sb(c, r)
	s.content_margin_left = pad
	s.content_margin_right = pad
	s.content_margin_top = pad
	s.content_margin_bottom = pad
	return s


## 視窗根容器（玻璃底、圓角）
static func page(pad := 34, bg := GLASS) -> PanelContainer:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", page_style(pad, bg))
	return p


static func page_style(pad := 34, bg := GLASS) -> StyleBoxFlat:
	var s := _sb(bg, 46)
	s.content_margin_left = pad
	s.content_margin_right = pad
	s.content_margin_top = pad
	s.content_margin_bottom = pad
	s.border_width_top = 2
	s.border_width_left = 2
	s.border_width_right = 2
	s.border_width_bottom = 2
	s.border_color = Color(1, 1, 1, 0.16)
	return s


static func boxed(parent: Node, c := CARD, pad := 20) -> VBoxContainer:
	var pc := PanelContainer.new()
	pc.add_theme_stylebox_override("panel", card(c, 24, pad))
	parent.add_child(pc)
	return vbox(pc, 10)


static func vbox(parent: Node = null, sep := 12) -> VBoxContainer:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", sep)
	if parent is ScrollContainer:
		v.size_flags_horizontal = Control.SIZE_EXPAND_FILL      # 捲動區的內容要填滿寬度
	if parent:
		parent.add_child(v)
	return v


static func hbox(parent: Node = null, sep := 12) -> HBoxContainer:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", sep)
	if parent:
		parent.add_child(h)
	return h


static func label(parent: Node, text: String, size := 30, color := INK, wrap := false) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	if wrap:
		l.autowrap_mode = TextServer.AUTOWRAP_ARBITRARY
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if parent:
		parent.add_child(l)
	return l


static func button(parent: Node, text: String, cb: Callable, size := 30, color := Color(-1, 0, 0)) -> Button:
	var b := Button.new()
	b.text = text
	b.add_theme_font_size_override("font_size", size)
	if color.r >= 0.0:
		for st in ["normal", "hover", "pressed"]:
			var s := (theme().get_stylebox(st, "Button") as StyleBoxFlat).duplicate() as StyleBoxFlat
			var c := color
			c.a = {"normal": 0.75, "hover": 1.0, "pressed": 0.6}[st]
			s.bg_color = c
			b.add_theme_stylebox_override(st, s)
	b.pressed.connect(cb)
	if parent:
		parent.add_child(b)
	return b


## 開關（膠囊形，像空間介面的 Toggle）
static func toggle(parent: Node, text: String, on: bool, cb: Callable, size := 28) -> CheckButton:
	var c := CheckButton.new()
	c.text = text
	c.button_pressed = on
	c.add_theme_font_size_override("font_size", size)
	c.add_theme_color_override("font_color", INK)
	c.add_theme_color_override("font_hover_color", INK)
	c.add_theme_color_override("font_pressed_color", INK)
	c.add_theme_color_override("font_hover_pressed_color", INK)
	c.add_theme_stylebox_override("normal", card(Color(1, 1, 1, 0.0), 20, 12))
	c.add_theme_stylebox_override("hover", card(Color(1, 1, 1, 0.14), 20, 12))
	c.add_theme_stylebox_override("pressed", card(Color(1, 1, 1, 0.0), 20, 12))
	c.add_theme_stylebox_override("hover_pressed", card(Color(1, 1, 1, 0.14), 20, 12))
	c.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	c.add_theme_icon_override("checked", _switch(true))
	c.add_theme_icon_override("unchecked", _switch(false))
	c.toggled.connect(cb)
	if parent:
		parent.add_child(c)
	return c


static var _sw := {}


static func _switch(on: bool) -> ImageTexture:
	if _sw.has(on):
		return _sw[on]
	var w := 84
	var h := 48
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	var bg := OK if on else Color(1, 1, 1, 0.25)
	var r := h / 2.0
	var kx := w - r if on else r
	for y in h:
		for x in w:
			var cx := clampf(x + 0.5, r, w - r)
			var d := Vector2(x + 0.5 - cx, y + 0.5 - r).length()
			var a := clampf(r - d, 0.0, 1.0)
			var col := Color(bg.r, bg.g, bg.b, bg.a * a)
			var kd := Vector2(x + 0.5 - kx, y + 0.5 - r).length()
			var ka := clampf(r - 4.0 - kd, 0.0, 1.0)
			col = col.lerp(Color(1, 1, 1, 1), ka)
			img.set_pixel(x, y, col)
	_sw[on] = ImageTexture.create_from_image(img)
	return _sw[on]


static func header(parent: Node, title: String, sub := "") -> void:
	var v := vbox(parent, 2)
	label(v, title, 44, INK)
	if sub != "":
		label(v, sub, 24, MUTED, true)


static func spacer(parent: Node, expand := true) -> Control:
	var c := Control.new()
	if expand:
		c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		c.size_flags_vertical = Control.SIZE_EXPAND_FILL
	parent.add_child(c)
	return c


static func scroll(parent: Node) -> ScrollContainer:
	var s := ScrollContainer.new()
	s.size_flags_vertical = Control.SIZE_EXPAND_FILL
	s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	s.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	parent.add_child(s)
	return s


static func clear(n: Node) -> void:
	for c in n.get_children():
		n.remove_child(c)
		c.queue_free()
