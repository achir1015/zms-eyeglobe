extends WorldPage
## 同步觀看：頭盔、Windows、Mac、線上版之間，用 8 碼同步碼看同一顆地球。

var _st: Label
var _peer: Label


func _ready() -> void:
	Sync.changed.connect(_page_draw)
	_page_draw()


func scene_name() -> String:
	return "同步觀看"


func on_close() -> void:
	super.on_close()
	if Sync.role == "view":
		Sync.stop()
		world.watching = false


func _page_draw() -> void:
	if not is_inside_tree():
		return
	Ui.clear(body)
	_bar = null
	_peer = null
	match Sync.role:
		"host":
			title("正在分享我的畫面", "請對方打開電腦版或線上版的「同步觀看」，輸入同步碼：")
			var l := Ui.label(body, "%s %s" % [Sync.code.left(4), Sync.code.right(4)], 110, Ui.WARM)
			l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			_st = Ui.label(body, "", 28, Ui.TEAL, true)
			Ui.label(body, "現在可以回主畫面玩任何遊戲，對方會同步看到你的地球、視線、題目與降落的地方，也能幫你打字查詢。", 27, Ui.INK, true)
			Ui.spacer(body)
			big(body, "停止分享", Sync.stop, Ui.BAD, 36, 104)
		"view":
			title("正在同步觀看", "同步碼 %s %s" % [Sync.code.left(4), Sync.code.right(4)])
			_st = Ui.label(body, "", 27, Ui.TEAL, true)
			var c := Ui.boxed(body, Ui.CARD, 22)
			c.size_flags_vertical = Control.SIZE_EXPAND_FILL
			_peer = Ui.label(c, Sync.peer_text if Sync.peer_text != "" else "等待對方的畫面…", 32, Ui.INK, true)
			Ui.spacer(body)
			big(body, "幫對方打字查詢", func(): App.main.ask_text("要幫對方查什麼？", "", Sync.send_query), Ui.BLUE, 34, 96)
			big(body, "結束觀看", _stop_view, Ui.BAD, 34, 96)
		_:
			title("同步觀看", "頭盔、Windows、Mac、網頁，用同步碼看同一顆地球。")
			big(body, "分享我的畫面", func(): Sync.start_host(), Ui.OK, 40, 124)
			big(body, "輸入同步碼觀看", _ask, Ui.BLUE, 40, 124)
			_st = Ui.label(body, "", 26, Ui.WARM, true)
			Ui.label(body, "・同一個 Wi-Fi 而且電腦開著管理伺服器時，走區網；不同地方就走網路。\n・網路同步會經過公用轉送服務，內容用同步碼加密。只傳地球位置、視線落點與題目文字，不傳鏡頭影像、聲音或房間畫面。\n・每次分享都是新的同步碼，停止後就失效。", 24, Ui.INK, true)


func _ask() -> void:
	App.main.ask_text("輸入 8 碼同步碼", str(App.settings.sync_code), view, "num")


func view(c: String) -> void:
	var e := Sync.start_view(c)
	if e != "":
		_st.text = e
		return
	world.watching = true
	world.globe.remote = true


func _stop_view() -> void:
	world.watching = false
	world.globe.remote = false
	Sync.stop()
	world.enter()


func _process(dt: float) -> void:
	super._process(dt)
	if _st and Sync.role != "":
		_st.text = Sync.status_text()


func sync_text() -> String:
	return "正在分享畫面"
