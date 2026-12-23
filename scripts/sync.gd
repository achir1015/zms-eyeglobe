extends Node
## 同步觀看（autoload「Sync」）：把頭盔裡的地球、降落地點、視線與題目，同步給電腦版（Windows／Mac）與線上版。
## 分享者按「分享我的畫面」得到 8 碼同步碼；觀看者輸入同步碼。觀看者也能幫忙打字查詢。
## 傳輸（兩條同時走，先到先用）：
##   區網：電腦上的管理伺服器 /api/sync（只暫存最新一筆，不寫入資料庫）
##   網路：公用 MQTT 轉送服務（WebSocket 加密連線）；內容另用同步碼 AES-256 加密＋驗證碼
## 只傳「地球的狀態」，不傳鏡頭影像、聲音或房間畫面。

signal changed

const BROKERS := ["wss://broker.emqx.io:8084/mqtt", "wss://broker.hivemq.com:8884/mqtt", "wss://test.mosquitto.org:8081/mqtt"]
const RATE := 0.22
const CONNECT_WAIT := 7.0              # 幾秒連不上就換下一個轉送服務
const SILENT_WAIT := 8.0               # 觀看者幾秒收不到畫面就換下一個（分享者可能在另一個）

var role := ""                         # ""、host 分享者、view 觀看者
var code := ""
var link := "off"                      # off、connecting、on
var peer_text := ""                    # 觀看者看到的說明文字
var last_rx := -1.0
var viewers := 0
var err := ""
var _ws: WebSocketPeer
var _topic := ""
var _key := PackedByteArray()
var _mac := PackedByteArray()
var _t := 0.0
var _ping := 0.0
var _retry := 0.0
var _hello := false
var _wait := 0.0                       # 這條連線等了幾秒（連線中、訂閱中、沒有畫面）
var _sub_ok := false
var _sub_t := 0.0
var _bye := false
var _broker := 0
var _rx := PackedByteArray()
var _seq := 0
var _sess := ""
var _seen := {}
var _views := {}
var _last_state := ""
var _idle := 0.0
var _lan_busy := false
var _lan_t := 0.0
var _lan_n := 0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS


func start_host() -> String:
	stop()
	var c := ""
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	for i in 8:
		c += str(rng.randi_range(0, 9))
	while int(c[0]) % BROKERS.size() == 2:   # 第三個服務常常沒有回應，新的同步碼不用它（舊版的同步碼仍看得到）
		c = str(rng.randi_range(0, 9)) + c.substr(1)
	_begin("host", c)
	return c


func start_view(c: String) -> String:
	var d := ""
	for ch in c:
		if ch >= "0" and ch <= "9":
			d += ch
	if d.length() != 8:
		return "同步碼是 8 個數字"
	stop()
	_begin("view", d)
	App.settings.sync_code = d
	App.save()
	return ""


func _begin(r: String, c: String) -> void:
	role = r
	code = c
	_topic = "zmseyeglobe/" + ("topic:" + c).sha256_text().left(24)
	_key = ("key:zmseyeglobe:" + c).sha256_buffer()
	_mac = ("mac:zmseyeglobe:" + c).sha256_buffer()
	_sess = str(randi()) + str(Time.get_ticks_usec())
	_broker = int(c[0]) % BROKERS.size()
	_seen = {}
	_views = {}
	viewers = 0
	last_rx = -1.0
	err = ""
	peer_text = ""
	_bye = false
	_connect()
	changed.emit()


func stop() -> void:
	if role == "host":
		_send({"bye": 1})
	if _ws:
		_ws.close()
		_ws = null
	role = ""
	code = ""
	link = "off"
	changed.emit()


# ---------------------------------------------------------- 加密
static func hmac(key: PackedByteArray, msg: PackedByteArray) -> PackedByteArray:
	var k := key.duplicate()
	k.resize(64)
	var a := PackedByteArray()
	var b := PackedByteArray()
	for i in 64:
		a.append(k[i] ^ 0x36)
		b.append(k[i] ^ 0x5c)
	return _sha(b + _sha(a + msg))


static func _sha(d: PackedByteArray) -> PackedByteArray:
	var h := HashingContext.new()
	h.start(HashingContext.HASH_SHA256)
	h.update(d)
	return h.finish()


func seal(d: Dictionary) -> PackedByteArray:
	var p := JSON.stringify(d).to_utf8_buffer()
	var pad := 16 - p.size() % 16
	for i in pad:
		p.append(pad)
	var iv := _sha((str(randi()) + _sess + str(Time.get_ticks_usec()) + str(_seq)).to_utf8_buffer()).slice(0, 16)
	var aes := AESContext.new()
	aes.start(AESContext.MODE_CBC_ENCRYPT, _key, iv)
	var c := iv + aes.update(p)
	aes.finish()
	return hmac(_mac, c).slice(0, 16) + c


func unseal(b: PackedByteArray) -> Variant:
	if b.size() < 48 or (b.size() - 32) % 16 != 0:
		return null
	var c := b.slice(16)
	if hmac(_mac, c).slice(0, 16) != b.slice(0, 16):
		return null
	var aes := AESContext.new()
	aes.start(AESContext.MODE_CBC_DECRYPT, _key, c.slice(0, 16))
	var p := aes.update(c.slice(16))
	aes.finish()
	var pad := p[p.size() - 1]
	if pad < 1 or pad > 16:
		return null
	return JSON.parse_string(p.slice(0, p.size() - pad).get_string_from_utf8())


# ---------------------------------------------------------- 送出
func _send(d: Dictionary) -> void:
	_seq += 1
	d.s = _sess
	d.n = _seq
	var b := seal(d)
	if link == "on":
		var t := (_topic + ("/h" if role == "host" else "/v")).to_utf8_buffer()
		var body := PackedByteArray([t.size() >> 8, t.size() & 255]) + t + b
		_packet(0x30, body)
	_lan_push(b)


## 觀看者幫忙打字：把查詢文字送到分享者那邊
func send_query(q: String) -> void:
	if role == "view":
		_send({"q": q.left(80)})


func _lan_push(b: PackedByteArray) -> void:
	if not Net.is_online() or _lan_busy:
		return
	_lan_busy = true
	await Net.call_api("POST", "/api/sync", {"room": _topic.get_slice("/", 1), "side": role, "d": Marshalls.raw_to_base64(b)}, false)
	_lan_busy = false


func _lan_poll() -> void:
	if not Net.is_online() or _lan_n > 1:
		return
	_lan_n += 1
	var r := await Net.call_api("GET", "/api/sync?room=%s&side=%s" % [_topic.get_slice("/", 1), "view" if role == "host" else "host"], null, false)
	_lan_n -= 1
	if r.ok and str(r.data.get("d", "")) != "" and role != "":
		_on_blob(Marshalls.base64_to_raw(str(r.data.d)))


# ---------------------------------------------------------- 收到
func _on_blob(b: PackedByteArray) -> void:
	var d = unseal(b)
	if typeof(d) != TYPE_DICTIONARY:
		return
	var s := str(d.get("s", ""))
	if s == _sess or int(d.get("n", 0)) <= int(_seen.get(s, 0)):
		return
	_seen[s] = int(d.n)
	var now := Time.get_ticks_msec() / 1000.0
	if role == "host":
		_views[s] = now
		if d.has("q"):
			_on_query(str(d.q))
	elif role == "view":
		if d.has("bye"):
			peer_text = "對方已結束分享"
			_bye = true
			changed.emit()
			return
		last_rx = now
		if typeof(d.get("w")) == TYPE_DICTIONARY:
			App.main.world.apply_state(d.w)
		var t := str(d.get("t", ""))
		if t != peer_text:
			peer_text = t
			changed.emit()


func _on_query(q: String) -> void:
	q = q.strip_edges()
	if q == "":
		return
	var m = App.main
	var busy: bool = m.window("seek") != null or m.window("person") != null or m.window("typing") != null
	m._note("觀看者傳來：%s" % q)
	if not busy and App.can("EXPL"):
		var w = m.window("search")
		if w == null:
			w = m.open_app("search")
		m.close_keys()
		w.ui.run(q)


func status_text() -> String:
	if role == "":
		return "沒有在同步"
	var how := []
	if link == "on":
		how.append("網路")
	if Net.is_online():
		how.append("區網")
	if how.is_empty() and not (role == "view" and last_rx >= 0.0):
		return "正在連線…" + ("（%s）" % err if err != "" else "")
	if role == "host":
		return "分享中（%s）・觀看者 %d 位" % ["＋".join(PackedStringArray(how)), viewers]
	var age := Time.get_ticks_msec() / 1000.0 - last_rx
	return "已連線（%s）・%s" % ["＋".join(PackedStringArray(how)) if not how.is_empty() else "重新連線中", "等待對方的畫面" if last_rx < 0.0 else ("同步中" if age < 6.0 else "對方 %d 秒沒有更新" % int(age))]


# ---------------------------------------------------------- MQTT 3.1.1（只用 QoS 0）
func _connect() -> void:
	if App.args.has("no-mqtt"):              # 測試：只走區網
		return
	link = "connecting"
	_hello = false                         # 每條新連線都要重新打招呼
	_sub_ok = false
	_wait = 0.0
	_ping = 0.0
	_rx = PackedByteArray()
	_ws = WebSocketPeer.new()
	_ws.supported_protocols = PackedStringArray(["mqtt"])
	_ws.inbound_buffer_size = 262144
	var url: String = "wss://127.0.0.1:9/mqtt" if App.args.has("bad-broker") and int(App.arg("bad-broker")) == _broker else BROKERS[_broker]
	if _ws.connect_to_url(url) != OK:
		_next("無法連線")


func _fail(why: String) -> void:
	err = why
	link = "connecting"
	_ws = null
	_retry = 3.0
	changed.emit()


## 換下一個轉送服務（觀看者會輪流找，所以分享者換了也找得到）
func _next(why: String) -> void:
	if _ws:
		_ws.close()
	var first := int(code[0]) % BROKERS.size()
	var order := [first]
	for i in 2:
		if i != first:
			order.append(i)
	_broker = order[(order.find(_broker) + 1) % order.size()]
	_fail(why)
	_retry = 0.4
	print("SYNC next ", _broker, " ", why)


func _subscribe() -> void:
	_sub_t = 0.0
	_packet(0x82, PackedByteArray([0, 1]) + _str(_topic + ("/v" if role == "host" else "/h")) + PackedByteArray([0]))


func _packet(head: int, body: PackedByteArray) -> void:
	var p := PackedByteArray([head])
	var n := body.size()
	while true:
		var b := n % 128
		n /= 128
		p.append(b | (128 if n > 0 else 0))
		if n == 0:
			break
	_ws.send(p + body, WebSocketPeer.WRITE_MODE_BINARY)


static func _str(s: String) -> PackedByteArray:
	var b := s.to_utf8_buffer()
	return PackedByteArray([b.size() >> 8, b.size() & 255]) + b


func _process(dt: float) -> void:
	if role == "":
		return
	if _ws == null:
		_retry -= dt
		if _retry <= 0.0:
			_connect()
	else:
		_ws.poll()
		_wait += dt
		_sub_t += dt
		match _ws.get_ready_state():
			WebSocketPeer.STATE_OPEN:
				if not _hello:
					_hello = true
					_packet(0x10, _str("MQTT") + PackedByteArray([4, 2, 0, 60]) + _str("eg" + _sess.md5_text().left(18)))
				while _ws and _ws.get_available_packet_count() > 0:
					_rx += _ws.get_packet()
				_parse()
				_ping += dt
				if _ping > 25.0 and _ws:
					_ping = 0.0
					_packet(0xC0, PackedByteArray())
				# 還沒確認訂閱，或沒有人來觀看：再訂閱一次（重複訂閱不影響）
				if link == "on" and _ws and _sub_t > (2.5 if not _sub_ok else 10.0) and (not _sub_ok or (role == "host" and viewers == 0)):
					_subscribe()
			WebSocketPeer.STATE_CLOSED:
				_next("轉送服務斷線，正在重連")
		if _ws:
			if not _sub_ok:
				if _wait > CONNECT_WAIT:
					_next("轉送服務沒有回應，換下一個")
			elif role == "view" and not _bye:
				var quiet := _wait if last_rx < 0.0 else minf(_wait, Time.get_ticks_msec() / 1000.0 - last_rx)
				if quiet > SILENT_WAIT:
					_next("還沒收到畫面，換下一個")
	_t += dt
	if _t >= RATE:
		_t = 0.0
		_tick()
	_lan_t += dt
	if _lan_t > (0.25 if role == "view" else 1.0):
		_lan_t = 0.0
		_lan_poll()


func _tick() -> void:
	_idle += RATE
	if role == "host":
		var now := Time.get_ticks_msec() / 1000.0
		var n := 0
		for k in _views:
			if now - float(_views[k]) < 12.0:
				n += 1
		if n != viewers:
			viewers = n
			changed.emit()
		var w: Dictionary = App.main.world.state()
		var t := ""
		if not App.main.windows.is_empty():
			var ui = App.main.windows.back().ui
			t = ui.sync_text() if ui.has_method("sync_text") else str(App.main.windows.back().title)
		var js := JSON.stringify([w, t])
		if js != _last_state or _idle > 2.0:
			_last_state = js
			_idle = 0.0
			_send({"w": w, "t": t})
	elif _idle > 4.0:
		_idle = 0.0
		_send({"hi": 1})


func _parse() -> void:
	while _rx.size() >= 2:
		var n := 0
		var mul := 1
		var i := 1
		while true:
			if i >= _rx.size():
				return
			var b := _rx[i]
			n += (b & 127) * mul
			mul *= 128
			i += 1
			if b & 128 == 0:
				break
		if _rx.size() < i + n:
			return
		var kind := _rx[0] >> 4
		var body := _rx.slice(i, i + n)
		_rx = _rx.slice(i + n)
		if kind == 2:
			if body.size() > 1 and body[1] == 0:
				link = "on"
				err = ""
				_subscribe()
				_idle = 9.0
				print("SYNC link on ", role)
				changed.emit()
			else:
				_ws.close()
		elif kind == 9 and body.size() > 2:
			if body[2] < 0x80:
				_sub_ok = true
				_wait = 0.0 if role == "view" else _wait
			else:
				_ws.close()
		elif kind == 3 and body.size() > 2:
			var tl := body[0] * 256 + body[1]
			_on_blob(body.slice(2 + tl))
