extends Node
## 聲音：介面音效（程式合成，不需檔案）、真人語音（assets/voice/<id>.mp3，IndexTTS 照真人樣本產生）。
## 語音檔不存在時只顯示字幕，不用電腦機器人聲。

signal line_started(id: String, text: String)
signal line_finished(id: String)

var voice := AudioStreamPlayer.new()
var pool: Array = []
var sfx := {}
var lines := {}                 # id -> 文字（assets/voice/lines.json）
var spoken_log: Array = []      # 測試用
var _cur := ""
var _timer := 0.0               # 沒有語音檔時，字幕顯示的倒數秒數


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(voice)
	voice.finished.connect(_done)
	for i in 6:
		var p := AudioStreamPlayer.new()
		add_child(p)
		pool.append(p)
	sfx.click = _tone([880.0], 0.05, 0.25)
	sfx.hover = _tone([1320.0], 0.025, 0.08)
	sfx.success = _tone([660.0, 880.0, 1320.0], 0.11, 0.3)
	sfx.fail = _tone([330.0, 247.0], 0.16, 0.3)
	sfx.chime = _tone([784.0, 1047.0], 0.18, 0.25)
	sfx.teleport = _tone([520.0, 780.0], 0.06, 0.15)
	sfx.blink = _tone([1568.0], 0.04, 0.15)
	sfx.pinch = _tone([1046.0], 0.03, 0.12)
	sfx.pop = _tone([1400.0, 2100.0], 0.04, 0.22)
	var f := FileAccess.open("res://assets/voice/lines.json", FileAccess.READ)
	if f:
		var d = JSON.parse_string(f.get_as_text())
		if typeof(d) == TYPE_DICTIONARY:
			lines = d


func vol() -> float:
	return clampf(float(App.settings.volume), 0.0, 1.0)


func play(sname: String, v := 1.0) -> void:
	if not sfx.has(sname) or vol() <= 0.001:
		return
	for p in pool:
		var ap := p as AudioStreamPlayer
		if not ap.playing:
			ap.stream = sfx[sname]
			ap.volume_db = linear_to_db(vol() * v)
			ap.play()
			return


## 合成短音：依序播放的頻率（每音 dur 秒），含柔和包絡
func _tone(freqs: Array, dur: float, amp: float) -> AudioStreamWAV:
	var rate := 22050
	var n := int(rate * dur)
	var data := PackedByteArray()
	data.resize(n * freqs.size() * 2)
	var k := 0
	for f in freqs:
		for i in n:
			var t := float(i) / rate
			var env := minf(1.0, i / (rate * 0.005)) * exp(-t * 18.0 / maxf(dur * 6.0, 0.2))
			var s := sin(TAU * float(f) * t) * 0.8 + sin(TAU * float(f) * 2.0 * t) * 0.2
			data.encode_s16(k, int(clampf(s * env * amp, -1.0, 1.0) * 32767.0))
			k += 2
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = rate
	w.data = data
	return w


# ---------- 真人語音 ----------

func text_of(id: String) -> String:
	return str(lines.get(id, ""))


func has_voice(id: String) -> bool:
	return ResourceLoader.exists("res://assets/voice/%s.mp3" % id)


## 念一句（id 對應 lines.json）。回傳預估秒數。
func say(id: String) -> float:
	stop_voice()
	_cur = id
	spoken_log.append(id)
	var text := text_of(id)
	line_started.emit(id, text)
	if App.settings.voice_on and has_voice(id):
		var st: AudioStream = load("res://assets/voice/%s.mp3" % id)
		voice.stream = st
		voice.volume_db = linear_to_db(maxf(vol(), 0.001))
		voice.play()
		return st.get_length()
	_timer = clampf(text.length() * 0.2, 2.5, 14.0)    # 只有字幕：依字數停留
	return _timer


func speaking() -> bool:
	return _cur != ""


func stop_voice() -> void:
	voice.stop()
	_timer = 0.0
	if _cur != "":
		var id := _cur
		_cur = ""
		line_finished.emit(id)


func _done() -> void:
	if _cur == "":
		return
	var id := _cur
	_cur = ""
	line_finished.emit(id)


func _process(dt: float) -> void:
	if _timer > 0.0:
		_timer -= dt
		if _timer <= 0.0:
			_done()
