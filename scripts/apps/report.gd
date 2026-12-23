extends AppPage
## 我的紀錄：使用紀錄、眼動校正歷史（誤差趨勢）、注視熱點紀錄；登入伺服器時可看伺服器上的紀錄，指導員可看全體報表。

var box: VBoxContainer
var tab := "rec"


func _ready() -> void:
	title("我的紀錄", "%s 的練習成績、眼動校正與熱點紀錄" % App.user_name())
	var h := Ui.hbox(body, 10)
	Ui.button(h, "使用紀錄", func(): _show("rec"), 26)
	Ui.button(h, "校正趨勢", func(): _show("calib"), 26)
	Ui.button(h, "熱點紀錄", func(): _show("heat"), 26)
	Ui.button(h, "排行榜", func(): _show("rank"), 26)
	if App.can("TEACH"):
		Ui.button(h, "全體報表（伺服器）", func(): _show("all"), 26)
	var sc := Ui.scroll(body)
	box = Ui.vbox(sc, 8)
	_show("rec")


const KIND := {"seek": "定點尋蹤", "person": "人物尋蹤", "typing": "解碼密語", "seek_total": "總分", "person_total": "總分", "typing_total": "總分", "explore": "探索", "search": "查詢", "calib": "校正"}


func _show(t: String) -> void:
	tab = t
	Ui.clear(box)
	var uid := str(App.settings.user)
	match t:
		"rec":
			var rs := App.my_records()
			var pend := Net.pending_count()
			Ui.label(box, "共 %d 筆%s" % [rs.size(), "，%d 筆等待上傳伺服器" % pend if pend > 0 else ""], 24, Ui.TEAL)
			if rs.is_empty():
				Ui.label(box, "還沒有紀錄。去玩「定點尋蹤」或做「眼動校正」吧！", 26, Ui.MUTED, true)
			var lst := rs.duplicate()
			lst.reverse()
			for r in lst.slice(0, 40):
				Ui.label(box, "%s　[%s]　%s　%d／%d" % [str(r.at).substr(5, 11), KIND.get(r.kind, r.kind), r.item, r.score, r.total], 23, Ui.INK, true)
		"calib":
			var cs := App.calibs.filter(func(c): return c.user == uid)
			if cs.is_empty():
				Ui.label(box, "還沒有校正紀錄。", 26, Ui.MUTED)
				return
			var ch := _Chart.new()
			ch.vals = cs.map(func(c): return float(c.err_deg))
			ch.custom_minimum_size = Vector2(0, 300)
			box.add_child(ch)
			for c in cs.slice(maxi(0, cs.size() - 15)):
				Ui.label(box, "%s　平均 %.2f°　最大 %.2f°　%s" % [str(c.at).substr(5, 11), c.err_deg, c.max_deg, c.source], 23)
		"heat":
			var gs := App.gazes.filter(func(g): return g.user == uid)
			if gs.is_empty():
				Ui.label(box, "還沒有熱點紀錄。玩一局遊戲或自由探索後，就會記錄您看過世界哪些地方。", 26, Ui.MUTED, true)
			if not gs.is_empty():
				var hm := _Heat.new()
				hm.pts = gs[-1].points
				hm.custom_minimum_size = Vector2(0, 560)
				box.add_child(hm)
				Ui.label(box, "上圖：最近一次「%s」看過的地方（越紅看越久）" % gs[-1].scene, 22, Ui.TEAL)
			for g in gs:
				Ui.label(box, "%s　%s　%d 秒　%d 個注視點　凝視 %d 次" % [str(g.at).substr(5, 11), g.scene, g.secs, g.points.size(), g.fixations], 23)
		"rank":
			if not Net.is_online():
				for k in [["seek_world", "定點尋蹤（全世界）"], ["seek_tw", "定點尋蹤（台灣）"], ["person", "人物尋蹤"], ["typing_zh", "解碼密語（中文）"], ["typing_en", "解碼密語（英文）"]]:
					Ui.label(box, "%s　我的最佳：%d 分" % [k[1], App.best_of(k[0])], 30, Ui.INK)
				Ui.label(box, "連上管理伺服器後，可以看到大家的排行榜。", 24, Ui.MUTED, true)
				return
			var rk: Dictionary = await Net.fetch_rank()
			Ui.clear(box)
			if not rk.ok:
				Ui.label(box, "請先到「帳號」登入，就能看到大家的排行榜。" if rk.error == "請先登入" else str(rk.error), 26, Ui.MUTED, true)
				return
			for k in [["seek_total", "定點尋蹤"], ["person_total", "人物尋蹤"], ["typing_total", "解碼密語"]]:
				Ui.label(box, k[1], 28, Ui.TEAL)
				var n := 0
				for row in rk.data.get("rank", {}).get(k[0], []):
					n += 1
					Ui.label(box, "第 %d 名　%s　%d 分" % [n, row.name, int(row.score)], 25)
				if n == 0:
					Ui.label(box, "還沒有成績，玩一局就會上榜。", 23, Ui.MUTED)
		"all":
			if not (Net.is_online() and App.server_user()):
				Ui.label(box, "請先在「帳號」連線管理伺服器並用指導員帳號登入。也可以在電腦的管理網頁看完整報表與熱點圖。", 26, Ui.MUTED, true)
				return
			Ui.label(box, "讀取中…", 24, Ui.MUTED)
			var r: Dictionary = await Net.fetch_report()
			Ui.clear(box)
			if not r.ok:
				Ui.label(box, "讀取失敗：" + str(r.error), 24, Ui.BAD)
				return
			for row in r.data.get("rows", []):
				Ui.label(box, "%s　%s　次數 %s　平均 %s" % [row.get("name", ""), row.get("dept", ""), row.get("n", 0), row.get("avg", "-")], 23)


class _Heat:
	extends Control
	var pts: Array = []

	func _draw() -> void:
		draw_texture_rect(load("res://assets/data/world_small.jpg"), Rect2(Vector2.ZERO, size), false, Color(0.75, 0.75, 0.75))
		var cell := {}
		var mx := 1
		for p in pts:
			var k := Vector2i(int(float(p[0]) * 120), int(float(p[1]) * 60))
			cell[k] = int(cell.get(k, 0)) + 1
			mx = maxi(mx, cell[k])
		for k in cell:
			var v: float = sqrt(float(cell[k]) / mx)
			var c := Color.from_hsv((1.0 - v) * 0.6, 1.0, 1.0, 0.25 + v * 0.35)
			var at := Vector2((k.x + 0.5) / 120.0 * size.x, (k.y + 0.5) / 60.0 * size.y)
			draw_circle(at, 7.0 + 16.0 * v, c)


class _Chart:
	extends Control
	var vals: Array = []

	func _draw() -> void:
		draw_rect(Rect2(Vector2.ZERO, size), Color(0, 0, 0, 0.25))
		var mx := 4.0
		for v in vals:
			mx = maxf(mx, v)
		var f := get_theme_default_font()
		for d in range(0, int(mx) + 1):
			var y := size.y - 30 - d / mx * (size.y - 50)
			draw_line(Vector2(50, y), Vector2(size.x - 10, y), Color(1, 1, 1, 0.08))
			draw_string(f, Vector2(8, y + 8), "%d°" % d, HORIZONTAL_ALIGNMENT_LEFT, -1, 20, Ui.MUTED)
		var pts := PackedVector2Array()
		for i in vals.size():
			var x := 60 + (size.x - 90) * (i / maxf(vals.size() - 1, 1))
			pts.append(Vector2(x, size.y - 30 - vals[i] / mx * (size.y - 50)))
		if pts.size() > 1:
			draw_polyline(pts, Ui.TEAL, 4, true)
		for p in pts:
			draw_circle(p, 7, Ui.TEAL)
		draw_string(f, Vector2(60, 24), "平均誤差（越低越準）", HORIZONTAL_ALIGNMENT_LEFT, -1, 22, Color.WHITE)
