class_name Warm
extends Node
## Mac 版（相容渲染器）開機暖身：顯示驅動要現場編譯每一種材質，一種約 0.4 秒，
## 全部擠在第一格會讓畫面停 3 秒、按什麼都沒反應。
## 做法：先只顯示平面介面，再一格加入一種材質；最後把「打開地球」會用到的材質也先編譯好。
## 用 layers 隱藏（不動 visible），不會和其他程式開關畫面互相干擾。

var _lbl: Label


static func needed() -> bool:
	return OS.get_name() == "macOS" and RenderingServer.get_current_rendering_method() == "gl_compatibility"


func run(root: Node3D, hud: CanvasLayer, extra: Array) -> void:
	if hud:
		_lbl = Ui.label(hud.get_child(0), "畫面準備中…", 26, Color.WHITE)
		_lbl.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
		_lbl.grow_horizontal = Control.GROW_DIRECTION_BOTH
	var groups := {}                       # 材質種類 → [[物件, 原本的 layers]]，依出現順序
	for n: VisualInstance3D in root.find_children("*", "GeometryInstance3D", true, false):
		if not n.is_visible_in_tree() or n.layers == 0:
			continue
		var k := _key(n)
		if not groups.has(k):
			groups[k] = []
		groups[k].append([n, n.layers])
		n.layers = 0
	await _frames(2)
	for k in groups:
		var first := true
		for it in groups[k]:
			var g = it[0]
			if not is_instance_valid(g):
				continue
			g.layers = it[1]
			if first:                       # 就算目前在畫面外，也讓驅動先編譯
				first = false
				_uncull(g)
		await _frames(2)
	if _lbl:
		_lbl.queue_free()                   # 主畫面已經完整，剩下的在背後準備
	await _extra(root, extra, groups)
	queue_free()


## 還沒出現過的材質：在鏡頭前放一個看不到的小點，畫一格就拿掉
func _extra(root: Node3D, nodes: Array, done: Dictionary) -> void:
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return
	for src: GeometryInstance3D in nodes:
		if not is_instance_valid(src):
			continue
		var k := _key(src)
		if done.has(k):
			continue
		done[k] = []
		var d: GeometryInstance3D
		if src is Label3D:
			d = src.duplicate(0)
			(d as Label3D).text = "地"
		else:
			d = MeshInstance3D.new()
			(d as MeshInstance3D).mesh = QuadMesh.new()
			d.material_override = _mat(src)
		d.visible = true
		d.top_level = true
		root.add_child(d)
		d.global_transform = Transform3D(cam.global_basis.scaled(Vector3.ONE * 0.0002), cam.global_position - cam.global_basis.z * 2.0)
		await _frames(2)
		if is_instance_valid(d):
			d.queue_free()


func _uncull(g: GeometryInstance3D) -> void:
	var m := g.extra_cull_margin
	g.extra_cull_margin = 16384.0
	await _frames(2)
	if is_instance_valid(g):
		g.extra_cull_margin = m


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


static func _mat(n: GeometryInstance3D) -> Material:
	if n.material_override:
		return n.material_override
	if n is MeshInstance3D and n.mesh and n.mesh.get_surface_count() > 0:
		return (n as MeshInstance3D).get_active_material(0)
	return null


## 材質種類：同一種只需要編譯一次
static func _key(n: GeometryInstance3D) -> String:
	if n is Label3D:
		return "L%s%s%s%s" % [n.billboard, n.no_depth_test, n.shaded, n.alpha_cut]
	var m := _mat(n)
	var c := "MM" if n is MultiMeshInstance3D else ""
	if m is ShaderMaterial:
		return c + "S%d" % (m as ShaderMaterial).shader.get_instance_id()
	if m is BaseMaterial3D:
		var a := [c, m.shading_mode, m.transparency, m.blend_mode, m.cull_mode, m.no_depth_test, m.billboard_mode, m.texture_filter,
			m.albedo_texture != null, m.normal_enabled, m.emission_enabled, m.rim_enabled, m.clearcoat_enabled,
			m.vertex_color_use_as_albedo, m.uv1_triplanar, m.fixed_size, m.grow]
		return ",".join(a.map(func(x): return str(x)))
	return c + n.get_class()
