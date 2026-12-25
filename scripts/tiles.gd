extends Node
## 圖磚中心（autoload「Tiles」）：衛星影像、地形高程、向量街圖的下載、排隊與本機快取。
## 全部是免費公開來源；快取放 user://tiles（超過上限時刪掉最舊的），線上版交給瀏覽器快取。
##   s2   Sentinel-2 cloudless 2016（EOX，CC BY 4.0）全球 10 公尺衛星影像
##   bm   NASA GIBS Blue Marble（公有領域）全球 500 公尺，地球儀拉近時用
##   tw   內政部國土測繪中心 正射影像（台灣，約 0.3 公尺）
##   dem  Mapzen／AWS Terrain Tiles（terrarium 編碼高程）
##   vec  OpenFreeMap（OpenStreetMap 資料，ODbL）建物、道路、水域

const SRC := {
	"s2": "https://tiles.maps.eox.at/wmts/1.0.0/s2cloudless_3857/default/g/{z}/{y}/{x}.jpg",
	"bm": "https://gibs.earthdata.nasa.gov/wmts/epsg3857/best/BlueMarble_ShadedRelief_Bathymetry/default/GoogleMapsCompatible_Level8/{z}/{y}/{x}.jpeg",
	"tw": "https://wmts.nlsc.gov.tw/wmts/PHOTO2/default/GoogleMapsCompatible/{z}/{y}/{x}",
	# 各國測繪機關的官方航照（免金鑰、標示來源即可）
	"fr": "https://data.geopf.fr/wmts?SERVICE=WMTS&REQUEST=GetTile&VERSION=1.0.0&LAYER=ORTHOIMAGERY.ORTHOPHOTOS&STYLE=normal&FORMAT=image/jpeg&TILEMATRIXSET=PM&TILEMATRIX={z}&TILEROW={y}&TILECOL={x}",
	"jp": "https://cyberjapandata.gsi.go.jp/xyz/seamlessphoto/{z}/{x}/{y}.jpg",
	"es": "https://www.ign.es/wmts/pnoa-ma?service=WMTS&request=GetTile&version=1.0.0&layer=OI.OrthoimageCoverage&style=default&format=image/jpeg&tilematrixset=GoogleMapsCompatible&tilematrix={z}&tilerow={y}&tilecol={x}",
	"nl": "https://service.pdok.nl/hwh/luchtfotorgb/wmts/v1_0/Actueel_orthoHR/EPSG:3857/{z}/{x}/{y}.jpeg",
	"ch": "https://wmts.geo.admin.ch/1.0.0/ch.swisstopo.swissimage/default/current/3857/{z}/{x}/{y}.jpeg",
	"at": "https://mapsneu.wien.gv.at/basemap/bmaporthofoto30cm/normal/google3857/{z}/{y}/{x}.jpeg",
	"us": "https://basemap.nationalmap.gov/arcgis/rest/services/USGSImageryOnly/MapServer/tile/{z}/{y}/{x}",
	"dem": "https://s3.amazonaws.com/elevation-tiles-prod/terrarium/{z}/{x}/{y}.png",
	"vec": "",
}
## 航照範圍：[來源, 最高層級, 緯度下, 緯度上, 經度左, 經度右]（邊界重疊時依序試，拿到空白就換下一個）
const ORTHO := [
	["nl", 19, 50.7, 53.6, 3.3, 7.3], ["ch", 19, 45.8, 47.9, 5.9, 10.6], ["at", 19, 46.3, 49.1, 9.5, 17.2],
	["fr", 19, 41.2, 51.2, -5.3, 9.7], ["es", 19, 27.5, 44.0, -18.3, 4.4], ["jp", 18, 24.0, 46.0, 122.9, 146.1],
	["us", 16, 18.0, 72.0, -180.0, -66.0],
]
const CREDIT := "影像：Sentinel-2 cloudless（EOX，含修改之 Copernicus Sentinel 資料 2016–2017，CC BY 4.0）、內政部國土測繪中心、IGN France（Licence Ouverte 2.0）、国土地理院 地理院タイル（加工）、IGN España PNOA（CC BY 4.0）、PDOK Beeldmateriaal.nl（CC BY 4.0）、swisstopo、basemap.at（CC BY 4.0）、USGS、NASA GIBS／Blue Marble　地形：Mapzen Terrain Tiles　街圖與地址：© OpenStreetMap 貢獻者（ODbL）、OpenFreeMap、OpenMapTiles　人物：維基百科（CC BY-SA）、Wikidata"
const MAX_REQ := 8
const CACHE_MB := 400

var _q: Array = []                     # 等待中的工作 {url, path, cb}
var _busy := 0
var _vec_tpl := ""
var _vec_wait := false
var fail_count := 0
var ok_count := 0
var web := OS.has_feature("web")

# 影像圖磚走連線池：少數幾條低優先權執行緒、連線重複使用（頭盔上每塊都重新握手會吃滿處理器）
class Job:
	extends RefCounted
	signal finished
	var url := ""
	var path := ""
	var data := PackedByteArray()
	var cancelled := false

const POOLED := ["s2", "bm", "tw", "dem", "fr", "jp", "es", "nl", "ch", "at", "us"]
var _jobs: Array = []
var _mx := Mutex.new()
var _sem := Semaphore.new()
var _threads: Array = []
var _quit := false
var _prune_task := -1
var _flying := 0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	if not web:
		DirAccess.make_dir_recursive_absolute("user://tiles")
		_prune_task = WorkerThreadPool.add_task(_prune, false, "整理圖磚快取")


## 要一塊圖磚；等到有結果才回傳（失敗回傳空陣列）
func get_tile(src: String, z: int, x: int, y: int) -> PackedByteArray:
	var n := 1 << z
	if y < 0 or y >= n:
		return PackedByteArray()
	x = posmod(x, n)
	var tpl: String = SRC.get(src, "")
	if src == "vec":
		tpl = await _vec_url()
		if tpl == "":
			return PackedByteArray()
	var url := tpl.replace("{z}", str(z)).replace("{x}", str(x)).replace("{y}", str(y))
	var path := "user://tiles/%s_%d_%d_%d.bin" % [src, z, x, y]
	if web or not src in POOLED:
		return await fetch(url, path)
	var j := Job.new()
	j.url = url
	j.path = path
	_start_pool()
	_mx.lock()
	_jobs.append(j)
	_mx.unlock()
	_sem.post()
	await j.finished
	return j.data


func _start_pool() -> void:
	if not _threads.is_empty():
		return
	for i in (3 if App.is_mobile() else 6):
		var t := Thread.new()
		t.start(_worker, Thread.PRIORITY_LOW)
		_threads.append(t)


## 程式要直接結束了（main.gd 的 bye()）：不再寫新的快取檔，免得留下寫到一半的圖磚
func stop_writing() -> void:
	_quit = true


func _exit_tree() -> void:
	_quit = true
	if _prune_task >= 0:
		WorkerThreadPool.wait_for_task_completion(_prune_task)
		_prune_task = -1
	for t in _threads:
		_sem.post()
	for t: Thread in _threads:
		t.wait_to_finish()
	_threads.clear()


func _worker() -> void:
	var conns := {}                        # 主機 → HTTPClient
	while true:
		_sem.wait()
		if _quit:
			return
		_mx.lock()
		var j: Job = _jobs.pop_front() if not _jobs.is_empty() else null
		if j:
			_flying += 1
		_mx.unlock()
		if j == null:
			continue
		if not j.cancelled:
			if FileAccess.file_exists(j.path):
				j.data = FileAccess.get_file_as_bytes(j.path)
			if j.data.is_empty():
				for attempt in 2:
					var res := _http_get(conns, j.url)
					j.data = res[1]
					if res[0] in [200, 204, 400, 404] or _quit:
						break
				if not j.data.is_empty() and not _quit:
					var f := FileAccess.open(j.path, FileAccess.WRITE)
					if f:
						f.store_buffer(j.data)
		_job_done.call_deferred(j)


func _job_done(j: Job) -> void:
	_mx.lock()
	_flying -= 1
	_mx.unlock()
	if j.data.is_empty():
		fail_count += 1
	else:
		ok_count += 1
	j.finished.emit()


## 在下載執行緒裡用同一條連線抓一個網址 → [狀態碼, 內容]
func _http_get(conns: Dictionary, url: String) -> Array:
	var rest := url.trim_prefix("https://")
	var host := rest.get_slice("/", 0)
	var c: HTTPClient = conns.get(host)
	var t_end := Time.get_ticks_msec() + 15000
	if c == null or c.get_status() != HTTPClient.STATUS_CONNECTED:
		c = HTTPClient.new()
		c.read_chunk_size = 65536
		conns.erase(host)
		if c.connect_to_host("https://" + host, 443, TLSOptions.client()) != OK:
			return [0, PackedByteArray()]
		while c.get_status() in [HTTPClient.STATUS_RESOLVING, HTTPClient.STATUS_CONNECTING]:
			c.poll()
			if _quit or Time.get_ticks_msec() > t_end:
				return [0, PackedByteArray()]
			OS.delay_msec(8)
		if c.get_status() != HTTPClient.STATUS_CONNECTED:
			return [0, PackedByteArray()]
	if c.request(HTTPClient.METHOD_GET, "/" + rest.substr(host.length() + 1), PackedStringArray([App.UA, "Accept: image/*"])) != OK:
		return [0, PackedByteArray()]
	while c.get_status() == HTTPClient.STATUS_REQUESTING:
		c.poll()
		if _quit or Time.get_ticks_msec() > t_end:
			return [0, PackedByteArray()]
		OS.delay_msec(6)
	if not c.has_response():
		return [0, PackedByteArray()]
	var code := c.get_response_code()
	var body := PackedByteArray()
	while c.get_status() == HTTPClient.STATUS_BODY:
		c.poll()
		var b := c.read_response_body_chunk()
		if b.is_empty():
			if _quit or Time.get_ticks_msec() > t_end:
				return [0, PackedByteArray()]
			OS.delay_msec(4)
		else:
			body.append_array(b)
	if c.get_status() == HTTPClient.STATUS_CONNECTED:
		conns[host] = c
	return [code, body if code == 200 else PackedByteArray()]


## 下載（有快取就讀快取）
func fetch(url: String, path := "") -> PackedByteArray:
	if path != "" and not web and FileAccess.file_exists(path):
		var c := FileAccess.get_file_as_bytes(path)
		if c.size() > 0:
			return c
	var job := {"url": url, "path": path, "done": false, "data": PackedByteArray()}
	_q.append(job)
	_pump()
	while not job.done:
		await get_tree().process_frame
	return job.data


## 取消還沒開始的下載（離開場景時）
func cancel_all() -> void:
	for j in _q:
		j.done = true
	_q.clear()
	_mx.lock()
	for j: Job in _jobs:                   # 仍由執行緒逐一領走並回報，不會有人一直等
		j.cancelled = true
	_mx.unlock()


func pending() -> int:
	return _q.size() + _busy + _jobs.size() + _flying


func _pump() -> void:
	while _busy < MAX_REQ and not _q.is_empty():
		_run(_q.pop_front())


func _run(job: Dictionary) -> void:
	_busy += 1
	for attempt in 2:
		var req := HTTPRequest.new()
		req.timeout = 20.0
		req.accept_gzip = not web          # 線上版由瀏覽器解壓
		req.use_threads = not web
		add_child(req)
		var headers := PackedStringArray() if web else PackedStringArray([App.UA])
		if req.request(job.url, headers) != OK:
			req.queue_free()
			continue
		var r: Array = await req.request_completed
		req.queue_free()
		if r[0] == HTTPRequest.RESULT_SUCCESS and r[1] == 200:
			job.data = r[3]
			break
		if r[1] in [204, 400, 404]:
			break
	if (job.data as PackedByteArray).size() > 0:
		ok_count += 1
		if str(job.path) != "" and not web:
			var f := FileAccess.open(job.path, FileAccess.WRITE)
			if f:
				f.store_buffer(job.data)
	else:
		fail_count += 1
	job.done = true
	_busy -= 1
	_pump()


## OpenFreeMap 的網址每週更新，要先問目前的版本
func _vec_url() -> String:
	while _vec_wait:
		await get_tree().process_frame
	if _vec_tpl != "":
		return _vec_tpl
	_vec_wait = true
	var b := await fetch("https://tiles.openfreemap.org/planet")
	var d = JSON.parse_string(b.get_string_from_utf8()) if b.size() > 0 else null
	if typeof(d) == TYPE_DICTIONARY and d.has("tiles"):
		_vec_tpl = str(d.tiles[0])
	_vec_wait = false
	return _vec_tpl


## 這個地點可用的高解析航照 → [來源, 最高層級]；沒有就回傳空陣列
func ortho(lat: float, lon: float) -> Array:
	if Geo.in_taiwan(lat, lon):
		return ["tw", 19]
	for o in ORTHO:
		if lat < o[2] or lat > o[3] or lon < o[4] or lon > o[5]:
			continue
		var c := Geo.tile(lat, lon, 16)
		var im: Image = await image_bg(await get_tile(o[0], 16, int(c.x), int(c.y)))
		if im and not blank(im):
			return [o[0], o[1]]
	return []


## 圖磚是不是空白（國界外常給全白或全黑）
static func blank(im: Image) -> bool:
	var w := im.get_width()
	var a := im.get_pixel(w / 2, w / 2)
	if a.a < 0.5:
		return true
	if minf(a.r, minf(a.g, a.b)) < 0.98 and maxf(a.r, maxf(a.g, a.b)) > 0.02:
		return false
	for j in 5:
		for i in 5:
			var p := im.get_pixel((w - 1) * i / 4, (w - 1) * j / 4)
			if p.a > 0.5 and absf(p.r - a.r) + absf(p.g - a.g) + absf(p.b - a.b) > 0.04:
				return false
	return true


## 在背景執行緒解碼（頭盔上在主執行緒解碼會掉幀）；convert：順便轉成指定格式
func image_bg(b: PackedByteArray, fmt := -1) -> Image:
	if web or b.size() < 12:
		var w := image(b)
		if w and fmt >= 0 and w.get_format() != fmt:
			w.convert(fmt)
		return w
	var res := [null]
	var id := WorkerThreadPool.add_task(func():
		var im := image(b)
		if im and fmt >= 0 and im.get_format() != fmt:
			im.convert(fmt)
		res[0] = im)
	while not WorkerThreadPool.is_task_completed(id):
		await get_tree().process_frame
	WorkerThreadPool.wait_for_task_completion(id)
	return res[0]


static func image(b: PackedByteArray) -> Image:
	if b.size() < 12:
		return null
	var im := Image.new()
	var e := FAILED
	if b[0] == 0xff and b[1] == 0xd8:
		e = im.load_jpg_from_buffer(b)
	elif b[0] == 0x89 and b[1] == 0x50:
		e = im.load_png_from_buffer(b)
	elif b[0] == 0x52 and b[8] == 0x57:
		e = im.load_webp_from_buffer(b)
	return im if e == OK and not im.is_empty() else null


## 快取太大時刪掉最舊的。在背景執行緒做，而且只查檔案大小、不打開檔案：
## Mac 上防毒會掃描每個打開的檔案，幾千個圖磚會讓畫面卡住十幾秒（這時按結束也沒反應）。
func _prune() -> void:
	var d := DirAccess.open("user://tiles")
	if d == null:
		return
	var list := []
	var total := 0
	for f in d.get_files():
		if _quit:
			return
		var p := "user://tiles/" + f
		var sz := FileAccess.get_size(p)
		if sz > 0:
			total += sz
			list.append([FileAccess.get_modified_time(p), sz, f])
	if total < CACHE_MB * 1048576:
		return
	list.sort_custom(func(a, b): return a[0] < b[0])
	for it in list:
		if _quit or total < CACHE_MB * 1048576 * 0.7:
			break
		d.remove(it[2])
		total -= it[1]
