extends AppPage
## 帳號：連線管理伺服器、用 PIN 碼登入（虛擬鍵盤）、單機模式的虛擬測試帳號、顯示目前權限。

var _mode := ""          # ""、ip 輸入位址、pin:<帳號> 輸入 PIN 碼
var _msg: Label
var box: VBoxContainer


func _ready() -> void:
	title("帳號", "連線到管理伺服器用自己的帳號登入；沒有伺服器也可以用虛擬測試帳號體驗。")
	var sc := Ui.scroll(body)
	box = Ui.vbox(sc, 14)
	Net.status_changed.connect(_refresh)
	Net.users_loaded.connect(func(_l): _refresh())
	App.user_changed.connect(_refresh)
	_refresh()


func _card() -> VBoxContainer:
	var c := Ui.boxed(box, Ui.CARD, 22)
	return c


func _refresh() -> void:
	if not is_inside_tree():
		return
	Ui.clear(box)
	var c0 := _card()
	Ui.label(c0, Net.status_text(), 26, Ui.TEAL if Net.is_online() else Ui.MUTED, true)
	var h0 := Ui.hbox(c0, 10)
	Ui.button(h0, "搜尋伺服器", func(): _mode = ""; Net.search(), 24)
	Ui.button(h0, "手動輸入位址", func(): _mode = "ip"; _refresh(), 24)
	if Net.is_online():
		Ui.button(h0, "改用單機模式", func(): Net.forget(); _refresh(), 24)
	if App.settings.user != "guest":
		var c1 := _card()
		Ui.label(c1, "目前登入：%s（%s）%s" % [App.user_name(), App.role_name(), "・伺服器帳號" if App.server_user() else "・本機帳號"], 28, Ui.INK, true)
		Ui.button(c1, "登出（改回訪客）", func(): Net.logout(); _refresh(), 24)
	if _mode == "ip":
		var k := Keypad.make(_card(), "輸入管理伺服器電腦的位址（電腦上「眼動查詢管理伺服器」總覽有寫，例如 192.168.1.20）", false, true, 21)
		k.set_value(str(App.settings.get("server_url", "")).replace("http://", "").split(":")[0])
		k.submitted.connect(func(v): _mode = ""; Net.connect_to(v); _refresh())
		k.cancelled.connect(func(): _mode = ""; _refresh())
		return
	if _mode.begins_with("pin:"):
		var uid := _mode.substr(4)
		var who := uid
		for u in Net.server_users:
			if str(u.uid) == uid:
				who = str(u.name)
		var ck := _card()
		var k := Keypad.make(ck, "%s　請輸入 PIN 碼" % who, true, false, 6)
		_msg = Ui.label(ck, "", 24, Ui.BAD, true)
		k.submitted.connect(func(v): _do_login(uid, v))
		k.cancelled.connect(func(): _mode = ""; _refresh())
		return
	var c := _card()
	if Net.is_online():
		Ui.label(c, "點自己的名字登入（%s）" % Net.company, 28, Ui.INK, true)
		if Net.server_users.is_empty():
			Ui.label(c, "伺服器沒有提供帳號清單（管理員可在「單位設定」開啟）。", 22, Ui.MUTED, true)
		for u in Net.server_users:
			var b := Ui.button(c, "%s　—　%s%s" % [u.name, u.role_name, "　" + str(u.dept) if str(u.get("dept", "")) != "" else ""], _pick_user.bind(str(u.uid)), 26)
			b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	else:
		Ui.label(c, "虛擬測試帳號（單機模式，捏一下直接登入）", 28, Ui.INK, true)
		for d in App.DEMO_USERS:
			var b := Ui.button(c, "%s　—　%s" % [d.name, App.role_name(d.role)], _login_demo.bind(d.id), 26)
			b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	var c2 := _card()
	Ui.label(c2, "%s 的功能權限" % App.user_name(), 28)
	var g := GridContainer.new()
	g.columns = 2
	g.add_theme_constant_override("h_separation", 30)
	c2.add_child(g)
	for f in App.FUNC_NAMES:
		var lv := App.level(f)
		Ui.label(g, "%s：%s" % [App.FUNC_NAMES[f], ["無", "使用", "維護"][clampi(lv, 0, 2)]], 22, Ui.INK if lv > 0 else Ui.MUTED)
	Ui.label(c2, "單機模式依角色套用；用伺服器帳號登入後，以管理員在電腦管理網頁設定的權限為準。新增帳號、設定 PIN 碼、權限請在電腦上做。", 20, Ui.MUTED, true)
	if Net.is_online() and App.can("ADMIN"):
		Ui.button(c2, "在電腦瀏覽器開啟管理網頁", func(): OS.shell_open(Net.server_url), 24)


func _pick_user(uid: String) -> void:
	if uid == "guest":
		_do_login(uid, "")
		return
	_mode = "pin:" + uid
	_refresh()


func _do_login(uid: String, pin: String) -> void:
	if _msg:
		_msg.text = "登入中…"
	var err: String = await Net.login_pin(uid, pin)
	if err != "":
		Snd.play("fail")
		if is_instance_valid(_msg):
			_msg.text = err
		return
	Snd.play("success")
	_mode = ""
	_refresh()


func _login_demo(id: String) -> void:
	App.login(id, str(App.users[id].get("pw", "")))
	Snd.play("success")
	_refresh()
