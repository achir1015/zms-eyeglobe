extends Node
## 連線「資料助秘眼動查詢遊戲管理伺服器」（電腦上的 MariaDB）：
## * 自動找伺服器：UDP 廣播 ZMSGLOBE? 到 48062，伺服器回覆連接埠；也可手動輸入位址。
## * 登入：點名字＋PIN 碼（VR 裡用數字鍵盤），取得權杖；帳號、角色、功能權限以伺服器為準。
## * 學習紀錄：完成就先存本機（離線也能用），連上伺服器後自動補傳（rid 相同不會重複）。
## * 電腦版：同一個資料夾有 server/ZMSGlobeServer.exe 時，開程式自動在背景帶起伺服器，關程式時跟著停止。

signal status_changed
signal users_loaded(list: Array)

const DISCOVERY_PORT := 48062
const DEFAULT_PORT := 48061

var status := "offline"          # offline 未連線、searching 搜尋中、online 已連線
var server_url := ""             # 例如 http://192.168.1.20:48061
var company := ""
var last_error := ""
var server_users: Array = []
var _udp: PacketPeerUDP
var _search_t := -1.0
var _timer := 0.0
var _flushing := false
var _bg_pid := -1
var _retry_left := 0             # 剛在背景帶起本機伺服器時，資料庫要幾秒才好 → 多找幾次


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	if App.settings.get("device_id", "") == "":
		App.settings.device_id = "%s-%d-%d" % [OS.get_name().to_lower(), Time.get_unix_time_from_system(), randi() % 100000]
		App.save()
	if App.args.has("no-server") or OS.has_feature("web"):
		return
	_start_local_server()
	if App.args.has("server"):
		_try_url(App.arg("server"))
	elif str(App.settings.get("server_url", "")) != "":
		_try_url(str(App.settings.server_url), true)
	else:
		search()


## 電腦版安裝資料夾裡附帶的管理伺服器 → 背景啟動（沒有視窗）。
## 不要用 OS.kill 停它：伺服器每 2 秒檢查本程式還在不在，不在了就先正常關閉 MariaDB 再結束。
func _start_local_server() -> void:
	if OS.get_name() != "Windows" or App.test_mode and not App.args.has("start-server"):
		return
	var exe := OS.get_executable_path().get_base_dir().path_join("server/ZMSGlobeServer.exe")
	if not FileAccess.file_exists(exe):
		return
	_bg_pid = OS.create_process(exe, ["--background", "--parent=%d" % OS.get_process_id()])
	if _bg_pid > 0:
		_retry_left = 10


func is_online() -> bool:
	return status == "online"


func device() -> Dictionary:
	var plat := "Quest" if App.xr and OS.get_name() == "Android" else OS.get_name()
	return {"id": App.settings.device_id, "platform": plat, "version": App.APP_VERSION}


# ---------------------------------------------------------- 找伺服器
func search() -> void:
	if status == "searching":
		return
	_set_status("searching")
	last_error = ""
	_udp = PacketPeerUDP.new()
	_udp.set_broadcast_enabled(true)
	if _udp.bind(0) != OK:
		_search_done("無法建立網路連線")
		return
	for host in ["255.255.255.255", "127.0.0.1"]:
		_udp.set_dest_address(host, DISCOVERY_PORT)
		_udp.put_packet("ZMSGLOBE?".to_utf8_buffer())
	_search_t = 0.0


func _search_done(err := "") -> void:
	_search_t = -1.0
	if _udp:
		_udp.close()
		_udp = null
	if err != "":
		last_error = err
		_set_status("offline")


func _process(dt: float) -> void:
	if _search_t >= 0.0:
		_search_t += dt
		while _udp and _udp.get_available_packet_count() > 0:
			var pkt := _udp.get_packet().get_string_from_utf8()
			var ip := _udp.get_packet_ip()
			var d = JSON.parse_string(pkt)
			if typeof(d) == TYPE_DICTIONARY and d.has("zmsglobe"):
				_search_done()
				_try_url("http://%s:%d" % [ip, int(d.get("port", DEFAULT_PORT))])
				return
		if _search_t > 0.6 and _search_t < 0.7 and _udp:
			_udp.set_dest_address("255.255.255.255", DISCOVERY_PORT)   # 再送一次（Wi-Fi 偶爾掉第一個廣播）
			_udp.put_packet("ZMSGLOBE?".to_utf8_buffer())
		if _search_t > 2.5:
			_search_done()
			_scan_subnet()             # 有些 Wi-Fi 會擋廣播 → 改成逐一詢問同網段的位址
	if status == "online":
		_timer += dt
		if _timer > 45.0:
			_timer = 0.0
			load_places()
			_heartbeat()


## 掃描同網段（x.x.x.1～254）的 48061 連接埠，每批 32 個同時問
func _scan_subnet() -> void:
	var prefix := ""
	for ip in IP.get_local_addresses():
		if ip.count(".") == 3 and not ip.begins_with("127.") and not ip.begins_with("169.254"):
			if ip.begins_with("192.168.") or ip.begins_with("10.") or ip.begins_with("172."):
				prefix = ip.substr(0, ip.rfind(".") + 1)
				break
	if prefix == "":
		_search_done("區網內找不到管理伺服器（請確認電腦已開啟「資料助秘眼動查詢遊戲管理伺服器」、同一個 Wi-Fi）")
		_retry()
		return
	print("DIAG scan ", prefix, "0/24")
	var found := [""]
	for start in range(1, 255, 32):
		var reqs := []
		for i in range(start, mini(start + 32, 255)):
			var url := "http://%s%d:%d" % [prefix, i, DEFAULT_PORT]
			reqs.append(url)
			_probe(url, found)
		var t := 0.0
		while t < 1.6 and found[0] == "":
			await get_tree().create_timer(0.2).timeout
			t += 0.2
		if found[0] != "":
			break
	if found[0] != "":
		_try_url(found[0])
	else:
		_search_done("區網內找不到管理伺服器（請確認電腦已開啟「資料助秘眼動查詢遊戲管理伺服器」、同一個 Wi-Fi，或用「手動輸入位址」）")
		_retry()


func _probe(url: String, found: Array) -> void:
	var req := HTTPRequest.new()
	req.timeout = 1.5
	add_child(req)
	if req.request(url + "/api/hello") != OK:
		req.queue_free()
		return
	var res: Array = await req.request_completed
	req.queue_free()
	if res[0] == HTTPRequest.RESULT_SUCCESS and res[1] == 200 and found[0] == "":
		if (res[3] as PackedByteArray).get_string_from_utf8().contains("zms-eyeglobe"):
			found[0] = url


func _retry() -> void:
	if _retry_left > 0:
		_retry_left -= 1
		get_tree().create_timer(4.0).timeout.connect(search)


## 手動輸入位址（192.168.1.20 或 192.168.1.20:48061）
func connect_to(addr: String) -> void:
	addr = addr.strip_edges()
	if addr == "":
		return
	if not addr.begins_with("http"):
		addr = "http://" + addr
	if addr.count(":") < 2:
		addr += ":%d" % DEFAULT_PORT
	_try_url(addr)


var _gen := 0


func _try_url(url: String, fallback_search := false) -> void:
	_gen += 1
	var my := _gen                    # 同時有好幾次連線嘗試時，只認最後一次
	_set_status("searching")
	var r := await call_api("GET", url + "/api/hello", null, false)
	if my != _gen:
		return
	if r.ok and str(r.data.get("server", "")) == "zms-eyeglobe":
		server_url = url
		company = str(r.data.get("company", ""))
		App.settings.server_url = url
		App.save()
		_set_status("online")
		load_users()
		load_places()
		flush()
		_heartbeat()
	elif fallback_search:
		_set_status("offline")
		search()
	else:
		last_error = "連不上 %s：%s" % [url, r.error]
		_set_status("offline")


func forget() -> void:
	server_url = ""
	App.settings.server_url = ""
	App.settings.token = ""
	App.save()
	_set_status("offline")


func _set_status(s: String) -> void:
	status = s
	status_changed.emit()


func status_text() -> String:
	match status:
		"online": return "已連線管理伺服器：%s（%s）" % [company, server_url.replace("http://", "")]
		"searching": return "正在尋找管理伺服器…"
	return "未連線管理伺服器（單機模式，紀錄先存在本機）" + ("\n" + last_error if last_error != "" else "")


# ---------------------------------------------------------- HTTP
## 回傳 {ok, data, error, code}
func call_api(method: String, url: String, body: Variant = null, auth := true) -> Dictionary:
	if not url.begins_with("http"):
		url = server_url + url
	var req := HTTPRequest.new()
	req.timeout = 8.0
	add_child(req)
	var headers := PackedStringArray(["Content-Type: application/json"])
	if auth and str(App.settings.get("token", "")) != "":
		headers.append("X-Token: " + str(App.settings.token))
	var data := "" if body == null else JSON.stringify(body)
	var err := req.request(url, headers, HTTPClient.METHOD_POST if method == "POST" else HTTPClient.METHOD_GET, data)
	if err != OK:
		req.queue_free()
		return {"ok": false, "error": "無法連線", "data": {}, "code": 0}
	var res: Array = await req.request_completed
	req.queue_free()
	var code: int = res[1]
	var txt := (res[3] as PackedByteArray).get_string_from_utf8()
	var parsed = JSON.parse_string(txt) if txt.begins_with("{") else null
	var d: Dictionary = parsed if typeof(parsed) == TYPE_DICTIONARY else {}
	if res[0] != HTTPRequest.RESULT_SUCCESS:
		return {"ok": false, "error": "伺服器沒有回應", "data": d, "code": code}
	if code != 200:
		if code == 400 and str(d.get("error", "")) == "請先登入" and auth:
			App.settings.token = ""
		return {"ok": false, "error": str(d.get("error", "錯誤 %d" % code)), "data": d, "code": code}
	return {"ok": true, "error": "", "data": d, "code": code}


# ---------------------------------------------------------- 帳號
func load_users() -> void:
	var r := await call_api("GET", "/api/users/brief", null, false)
	if r.ok:
		server_users = r.data.get("users", [])
		users_loaded.emit(server_users)


## 管理伺服器上的自訂題目（管理網頁「題庫」）→ 併入出題與離線查詢
func load_places() -> void:
	var r := await call_api("GET", "/api/places", null, false)
	if r.ok:
		Lookup.custom = r.data.get("places", [])


func fetch_rank() -> Dictionary:
	return await call_api("GET", "/api/rank")


## PIN 碼登入；成功回傳 ""，失敗回傳錯誤訊息
func login_pin(uid: String, pin: String) -> String:
	var body := {"uid": uid, "device": device()}
	if uid != "guest":
		body.pin = pin
	var r := await call_api("POST", "/api/login", body, false)
	if not r.ok:
		return r.error
	var u: Dictionary = r.data.user
	App.settings.token = str(r.data.token)
	App.settings.token_uid = uid
	App.users[uid] = {"name": u.name, "role": u.role, "pw": "", "server": true, "perms": u.perms, "dept": u.get("dept", "")}
	App.set_user(uid)
	flush()
	return ""


func logout() -> void:
	if is_online() and str(App.settings.get("token", "")) != "":
		call_api("POST", "/api/logout", {})
	App.settings.token = ""
	App.settings.token_uid = ""
	App.set_user("guest")


func _heartbeat() -> void:
	if str(App.settings.get("token", "")) == "":
		return
	flush()
	var r := await call_api("POST", "/api/ping", {"platform": device().platform, "version": App.APP_VERSION})
	if r.ok and r.data.has("user"):
		var u: Dictionary = r.data.user
		var uid := str(u.uid)
		if App.users.has(uid):
			App.users[uid].perms = u.perms           # 管理員在電腦改了權限，VR 端隨後更新
			App.users[uid].role = u.role
			App.perms_changed()
	elif not r.ok and r.code == 0:
		_set_status("offline")
		last_error = "與管理伺服器的連線中斷，紀錄會先存在本機"


# ---------------------------------------------------------- 學習紀錄
func pending_count() -> int:
	var n := 0
	for r in App.records:
		if not r.get("synced", false) and str(r.user) != "guest" and r.get("kind", "") != "demo":
			n += 1
	return n


## 上傳目前登入者尚未上傳的紀錄
func flush() -> void:
	if _flushing or not is_online() or str(App.settings.get("token", "")) == "":
		return
	var uid := str(App.settings.get("token_uid", ""))
	var batch := []
	for r in App.records:
		if not r.get("synced", false) and str(r.user) == uid and r.has("rid") and r.get("kind", "") != "demo":
			batch.append({"rid": r.rid, "kind": r.kind, "item": r.item, "score": r.score, "total": r.total, "at": r.at})
	_flush_eye(uid)
	if batch.is_empty():
		return
	_flushing = true
	var res := await call_api("POST", "/api/records", {"records": batch})
	_flushing = false
	if res.ok:
		var saved: Array = res.data.get("saved", [])
		for r in App.records:
			if r.has("rid") and r.rid in saved:
				r.synced = true
		App.save()
		status_changed.emit()
		if _has_pending_for(uid):
			flush.call_deferred()          # 上傳期間又多了新紀錄


## 眼動校正、注視熱點：一筆一筆上傳（熱點資料比較大）
var _eye_busy := false


func _flush_eye(uid: String) -> void:
	if _eye_busy:
		return
	_eye_busy = true
	for list_name in ["calibs", "gazes"]:
		var list: Array = App.get(list_name)
		for r in list:
			if r.get("synced", false) or str(r.user) != uid:
				continue
			var body: Dictionary = r.duplicate()
			body.erase("synced")
			body.erase("user")
			var res := await call_api("POST", "/api/calib" if list_name == "calibs" else "/api/gaze", body)
			if not res.ok:
				_eye_busy = false
				return
			r.synced = true
	App.save()
	_eye_busy = false
	status_changed.emit()


func pending_eye() -> int:
	var n := 0
	for r in App.calibs + App.gazes:
		if not r.get("synced", false) and str(r.user) != "guest":
			n += 1
	return n


func fetch_calibs() -> Dictionary:
	return await call_api("GET", "/api/calib?limit=30")


func _has_pending_for(uid: String) -> bool:
	for r in App.records:
		if not r.get("synced", false) and str(r.user) == uid and r.has("rid") and r.get("kind", "") != "demo":
			return true
	return false


func fetch_records(uid := "") -> Dictionary:
	return await call_api("GET", "/api/records?limit=60" + ("&uid=" + uid.uri_encode() if uid != "" else ""))


func fetch_report() -> Dictionary:
	return await call_api("GET", "/api/report")
