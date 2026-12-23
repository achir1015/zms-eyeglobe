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
	"dem": "https://s3.amazonaws.com/elevation-tiles-prod/terrarium/{z}/{x}/{y}.png",
	"vec": "",
}
const CREDIT := "影像：Sentinel-2 cloudless（EOX，含修改之 Copernicus Sentinel 資料 2016–2017，CC BY 4.0）、內政部國土測繪中心、NASA GIBS／Blue Marble　地形：Mapzen Terrain Tiles　街圖與地址：© OpenStreetMap 貢獻者（ODbL）、OpenFreeMap、OpenMapTiles　人物：維基百科（CC BY-SA）、Wikidata"
const MAX_REQ := 8
const CACHE_MB := 400

var _q: Array = []                     # 等待中的工作 {url, path, cb}
var _busy := 0
var _vec_tpl := ""
var _vec_wait := false
var fail_count := 0
var ok_count := 0
var web := OS.has_feature("web")


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	if not web:
		DirAccess.make_dir_recursive_absolute("user://tiles")
		_prune.call_deferred()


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
	return await fetch(url, "user://tiles/%s_%d_%d_%d.bin" % [src, z, x, y])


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


func pending() -> int:
	return _q.size() + _busy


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


func _prune() -> void:
	var d := DirAccess.open("user://tiles")
	if d == null:
		return
	var list := []
	var total := 0
	for f in d.get_files():
		var p := "user://tiles/" + f
		var fa := FileAccess.open(p, FileAccess.READ)
		if fa:
			var sz := fa.get_length()
			total += sz
			list.append([FileAccess.get_modified_time(p), sz, f])
	if total < CACHE_MB * 1048576:
		return
	list.sort_custom(func(a, b): return a[0] < b[0])
	for it in list:
		if total < CACHE_MB * 1048576 * 0.7:
			break
		d.remove(it[2])
		total -= it[1]
