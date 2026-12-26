extends AppPage
## 關於與更新：版本、檢查更新（Windows 自動下載安裝；Quest／Mac 開下載頁）、署名、隱私說明。

var st: Label
var bar: ProgressBar
var upd: Button


func _ready() -> void:
	var h := Ui.hbox(body, 20)
	var ic := TextureRect.new()
	ic.texture = load("res://icon.png")
	ic.custom_minimum_size = Vector2(150, 150)
	ic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	h.add_child(ic)
	var v := Ui.vbox(h, 6)
	Ui.label(v, App.APP_NAME, 44)
	Ui.label(v, "版本 %s（%s）" % [Updater.current_version(), Updater.platform_name() if not App.xr else "Meta Quest"], 26, Ui.MUTED)
	Ui.label(v, "開發：吳玉柱 先生 與 Claude AI Opus 5.6", 26, Ui.TEAL)
	Ui.label(body, "《蒼穹之眼：全球實境追蹤者》：用眼睛在真實的地球上找地點、找人物、打字解謎。可用注音、中文、英文查地址與公眾人物，降落看真實地形與建築，並同步給電腦版與線上版一起看。", 24, Ui.INK, true)
	Ui.label(body, "隱私：眼動資料只存在本機；登入您自己單位的管理伺服器時才上傳到那台電腦。查詢文字只送到 OpenStreetMap 與維基百科。同步觀看只傳地球畫面的狀態與視線位置，用同步碼加密，不傳鏡頭影像與聲音。", 21, Ui.MUTED, true)
	Ui.label(body, "地圖資料 © OpenStreetMap 貢獻者、OpenFreeMap、NASA Blue Marble／Black Marble、EOX Sentinel-2 cloudless（內含 Copernicus Sentinel 資料）、Mapzen 地形、Natural Earth。", 19, Ui.MUTED, true)
	Ui.spacer(body)
	st = Ui.label(body, "", 26, Ui.INK, true)
	bar = ProgressBar.new()
	bar.visible = false
	bar.custom_minimum_size = Vector2(0, 20)
	body.add_child(bar)
	var h2 := Ui.hbox(body, 12)
	if Updater.by_store():
		st.text = "更新由 Meta Horizon 商店自動安裝。"
		return
	Ui.button(h2, "檢查更新", func(): st.text = "檢查中…"; Updater.check(), 28, Ui.BLUE)
	upd = Ui.button(h2, "下載並更新", func(): Updater.apply_update(), 28, Ui.OK)
	upd.visible = false
	Ui.button(h2, "官方網站", func(): OS.shell_open(Updater.SITE), 26)
	Updater.checked.connect(_on_checked)
	Updater.progress.connect(func(r, t): bar.visible = true; bar.value = r * 100; st.text = t)
	Updater.failed.connect(func(m): st.text = "更新失敗：" + m)


func _on_checked(has: bool, latest: String, notes: String) -> void:
	if has:
		st.text = "有新版本 %s！\n%s" % [latest, notes]
		upd.visible = true
	else:
		st.text = "已經是最新版（%s）。" % Updater.current_version()
