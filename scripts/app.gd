extends Node
## 全域：版本、設定、使用者（帳號／權限）、學習紀錄、測試參數。
## 資料先存在本機 user://；連上「資料助秘眼動查詢遊戲管理伺服器」（MariaDB）後自動同步。

const APP_VERSION := "1.0.4"
const APP_NAME := "資料助秘眼動查詢遊戲"
const SHORT_NAME := "眼動查詢"
const CREDIT := "開發：吳玉柱 先生 與 Claude AI Opus 5.6"
const PKG := "com.achir.zmseyeglobe"
const UA := "User-Agent: EyeQueryGame/%s" % APP_VERSION

const ROLES := {
	"admin": {"name": "管理員"},
	"teacher": {"name": "指導員"},
	"student": {"name": "使用者"},
	"guest": {"name": "訪客"},
}

## 功能權限（與管理伺服器相同）：等級 0 無、1 使用、2 維護。單機模式依角色套用；連上伺服器後以伺服器設定為準
const FUNC_NAMES := {"HOME": "主畫面與語音教學", "CALIB": "眼動校正", "EXPL": "自由探索與查詢", "GAME": "眼動查詢遊戲", "SYNC": "同步觀看",
	"PASS": "通透模式", "HAND": "偵測雙手", "HEAT": "注視熱點分析", "QBANK": "題庫維護", "REPT": "使用報表", "USER": "帳號與權限管理"}
const ROLE_FUNCS := {
	"admin": {"HOME": 2, "CALIB": 2, "EXPL": 2, "GAME": 2, "SYNC": 2, "PASS": 2, "HAND": 2, "HEAT": 2, "QBANK": 2, "REPT": 2, "USER": 2},
	"teacher": {"HOME": 1, "CALIB": 2, "EXPL": 1, "GAME": 1, "SYNC": 2, "PASS": 1, "HAND": 1, "HEAT": 2, "QBANK": 2, "REPT": 1, "USER": 0},
	"student": {"HOME": 1, "CALIB": 1, "EXPL": 1, "GAME": 1, "SYNC": 1, "PASS": 1, "HAND": 1, "HEAT": 1, "QBANK": 0, "REPT": 0, "USER": 0},
	"guest": {"HOME": 1, "CALIB": 1, "EXPL": 1, "GAME": 1, "SYNC": 1, "PASS": 1, "HAND": 1, "HEAT": 1, "QBANK": 0, "REPT": 0, "USER": 0},
}
const PERM_MAP := {"ADMIN": ["USER", 2], "TEACH": ["REPT", 1]}

signal user_changed

## 虛擬測試用範例帳號（學習與測試用，密碼都是 demo123；與管理伺服器的範例帳號相同）
const DEMO_USERS := [
	{"id": "demo_admin", "name": "示範管理員", "role": "admin", "pw": "demo123"},
	{"id": "demo_teacher", "name": "林曉晴 職能治療師（示範指導員）", "role": "teacher", "pw": "demo123"},
	{"id": "demo_s1", "name": "王建民（示範使用者）", "role": "student", "pw": "demo123"},
	{"id": "demo_s2", "name": "黃美玲（示範使用者）", "role": "student", "pw": "demo123"},
	{"id": "guest", "name": "訪客", "role": "guest", "pw": ""},
]

const DEFAULTS := {
	"volume": 0.8,
	"music_volume": 0.6,
	"voice_on": true,
	"subtitles": true,
	"tutorial_done": false,
	"app_intro": {},              # 各 App 第一次開啟時的語音說明（念過就記住）
	"click_pinch": true,          # 手指捏合＝點一下（Quest Pro 手部追蹤）
	"click_dwell": false,         # 注視停留＝點一下（手不方便的人）
	"click_blink": true,          # 刻意眨眼（閉眼 0.4～1.2 秒）＝點一下（Quest Pro 臉部追蹤）
	"dwell": 1.0,
	"auto_dwell": true,           # 偵測不到雙手（也沒用手把）時，自動改用注視停留點選
	"gaze_smooth": 0.5,           # 視線平滑（0 最靈敏～1 最穩）
	"hover_fx": true,             # 看到的東西會發亮、放大（空間介面的注視回饋）
	"show_gaze": false,           # 顯示視線點（除錯／教學用）
	"pc_gaze": "mouse",           # 電腦版的「眼睛」：mouse 滑鼠、sim 模擬眼動（虛擬測試範例）、tobii 眼動鼠（Tobii 眼動儀）
	"env": "auto",                # auto（＝太空觀測站）、passthrough（Quest 通透模式）、room 虛擬客廳、stars 太空觀測站
	"env_base": "stars",          # 通透模式禁止時回到哪個背景
	"hands_on": true,            # 偵測雙手：true 使用、false 禁止
	"gaze_turn": true,           # 視線牽引：看地球邊緣，地球會自動轉過來
	"borders": true,             # 國界線
	"region": "world",           # 出題範圍 world／tw
	"best": {},                  # 個人最佳 {uid: {遊戲: 分數}}
	"sync_code": "",             # 上次使用的同步碼
	"home_yaw": 0.0,
	"quality": "high",
	"user": "guest",
	"device_id": "",
	"server_url": "",
	"token": "",
	"token_uid": "",
	"gaze_offset": {},            # 每位使用者的校正偏移 {uid: [yaw 度, pitch 度]}
}

var settings := DEFAULTS.duplicate(true)
var users := {}                  # id -> {name, role, pw}
var records := []                # 使用紀錄 [{user, kind, item, score, total, at}]
var calibs := []                 # 眼動校正 [{rid, user, at, points, err_deg, max_deg, source, detail, synced}]
var gazes := []                  # 注視熱點 [{rid, user, at, scene, secs, fixations, points, source, synced}]
var test_mode := false
var args := {}
var xr := false                  # 是否在 VR 頭戴裝置中
var phone := false               # 手機陪伴版（iPhone／Android 手機，沒有頭盔）
var passthrough := false         # Quest 真實房間透視是否開著
var main: Node                   # 主場景（main.gd），App 用來開關視窗、呼叫教學


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	var argv := Array(OS.get_cmdline_user_args())
	# Quest 除錯：adb push 到 /sdcard/Android/data/<套件>/files/args.txt（每行一個 --參數）
	if OS.get_name() == "Android":
		var fa := FileAccess.open("/sdcard/Android/data/%s/files/args.txt" % PKG, FileAccess.READ)
		if fa:
			for line in fa.get_as_text().split("\n"):
				if line.strip_edges() != "":
					argv.append(line.strip_edges())
			print("DIAG args.txt ", argv)
	for a: String in argv:
		if a.begins_with("--"):
			var kv := a.substr(2).split("=", true, 1)
			args[kv[0]] = kv[1] if kv.size() > 1 else "1"
	test_mode = args.has("test")
	_load()
	if test_mode:
		settings = DEFAULTS.duplicate(true)
		settings.tutorial_done = true
		if args.has("dwell"):
			settings.click_dwell = true
		if args.has("pc-gaze"):
			settings.pc_gaze = args["pc-gaze"]
		if args.has("env"):
			settings.env = args["env"]
		if args.has("user"):
			settings.user = args.user
	for u in DEMO_USERS:
		if not users.has(u.id):
			users[u.id] = {"name": u.name, "role": u.role, "pw": u.pw, "demo": true}


static func is_mobile() -> bool:
	return OS.has_feature("mobile") or OS.has_feature("android") or OS.has_feature("ios") or OS.get_name() in ["iOS", "Android"]


func arg(key: String, def := "") -> String:
	return str(args.get(key, def))


# ---------- 使用者與權限 ----------

func user() -> Dictionary:
	return users.get(settings.user, users.get("guest", {"name": "訪客", "role": "guest"}))


func user_name() -> String:
	return str(user().get("name", "訪客"))


func role_name(role: String = "") -> String:
	if role == "":
		role = str(user().get("role", "guest"))
	return str(ROLES.get(role, ROLES.guest).name)


## 權限檢查：can("TEACH")（舊名稱）或 can("GAME")、can("USER", 2)
func can(perm: String, need := 1) -> bool:
	if PERM_MAP.has(perm):
		need = PERM_MAP[perm][1]
		perm = PERM_MAP[perm][0]
	return level(perm) >= need


func level(func_code: String) -> int:
	var u := user()
	if u.get("server", false) and typeof(u.get("perms")) == TYPE_DICTIONARY:
		return int(u.perms.get(func_code, 0))
	return int(ROLE_FUNCS.get(str(u.get("role", "guest")), ROLE_FUNCS.guest).get(func_code, 0))


## 是否用伺服器帳號登入（權限由管理員設定，VR 裡會鎖住沒有權限的教室）
func server_user() -> bool:
	return bool(user().get("server", false))


func set_user(id: String) -> void:
	settings.user = id
	save()
	user_changed.emit()


func perms_changed() -> void:
	save()
	user_changed.emit()


func login(id: String, pw: String) -> bool:
	if not users.has(id):
		return false
	if str(users[id].get("pw", "")) != pw:
		return false
	set_user(id)
	return true


func add_user(id: String, uname: String, role: String, pw: String) -> String:
	if not can("ADMIN"):
		return "只有管理員可以新增帳號"
	id = id.strip_edges()
	if id == "" or users.has(id):
		return "帳號已存在或空白"
	users[id] = {"name": uname, "role": role, "pw": pw}
	save()
	return ""


# ---------- 學習紀錄 ----------

func record(kind: String, item: String, score: int, total: int) -> void:
	records.append({"user": settings.user, "kind": kind, "item": item, "score": score, "total": total,
		"at": Time.get_datetime_string_from_system(false, true), "synced": false,
		"rid": new_rid()})
	save()
	if has_node("/root/Net"):
		get_node("/root/Net").flush()


func my_records(uid: String = "") -> Array:
	if uid == "":
		uid = settings.user
	return records.filter(func(r): return r.user == uid)


func new_rid() -> String:
	return "%s-%d-%d" % [str(settings.get("device_id", "dev")).substr(0, 24), int(Time.get_unix_time_from_system() * 1000.0), randi() % 1000000]


func now_str() -> String:
	return Time.get_datetime_string_from_system(false, true)


func add_calib(points: int, err: float, mx: float, source: String, detail: Array) -> void:
	calibs.append({"rid": new_rid(), "user": settings.user, "at": now_str(), "points": points, "err_deg": snappedf(err, 0.01),
		"max_deg": snappedf(mx, 0.01), "source": source, "detail": detail, "synced": false})
	record("calib", "眼動校正 %d 點（平均誤差 %.2f°）" % [points, err], clampi(int(round(100.0 - err * 20.0)), 0, 100), 100)


func add_gaze(scene: String, secs: float, fixations: int, pts: Array, source: String) -> void:
	gazes.append({"rid": new_rid(), "user": settings.user, "at": now_str(), "scene": scene, "secs": snappedf(secs, 0.1),
		"fixations": fixations, "points": pts, "source": source, "synced": false})
	if gazes.size() > 40:
		gazes = gazes.slice(gazes.size() - 40)
	save()
	if has_node("/root/Net"):
		get_node("/root/Net").flush()


## 偵測雙手：設定「使用」而且有權限才會理會雙手
func hands_allowed() -> bool:
	return bool(settings.hands_on) and level("HAND") >= 1


func pass_allowed() -> bool:
	return level("PASS") >= 1


## 個人最佳成績；回傳 true＝破紀錄
func best(kind: String, score: int) -> bool:
	var uid := str(settings.user)
	if not settings.best.has(uid):
		settings.best[uid] = {}
	var old := int(settings.best[uid].get(kind, 0))
	if score > old:
		settings.best[uid][kind] = score
		save()
	return score > old and old > 0


func best_of(kind: String) -> int:
	return int(settings.best.get(str(settings.user), {}).get(kind, 0))


## 校正偏移（度）：[yaw, pitch]
func gaze_offset() -> Vector2:
	var o = settings.gaze_offset.get(settings.user, [0.0, 0.0])
	return Vector2(float(o[0]), float(o[1]))


# ---------- 存讀 ----------

func _load() -> void:
	var d = _read_json("user://settings.json")
	if typeof(d) == TYPE_DICTIONARY:
		for k in d:
			if settings.has(k):
				settings[k] = d[k]
		if not d.has("auto_dwell"):          # 1.0.0 的舊設定：免手點選改為預設開啟
			settings.click_blink = true
	var u = _read_json("user://users.json")
	if typeof(u) == TYPE_DICTIONARY:
		users = u
	var r = _read_json("user://records.json")
	if typeof(r) == TYPE_ARRAY:
		records = r
	var c = _read_json("user://calibs.json")
	if typeof(c) == TYPE_ARRAY:
		calibs = c
	var g = _read_json("user://gazes.json")
	if typeof(g) == TYPE_ARRAY:
		gazes = g


func _read_json(path: String) -> Variant:
	if not FileAccess.file_exists(path):
		return null
	return JSON.parse_string(FileAccess.get_file_as_string(path))


func save() -> void:
	if test_mode:
		return
	_write("user://settings.json", settings)
	_write("user://users.json", users)
	_write("user://records.json", records)
	_write("user://calibs.json", calibs)
	_write("user://gazes.json", gazes)


func _write(path: String, data: Variant) -> void:
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify(data, "\t"))
