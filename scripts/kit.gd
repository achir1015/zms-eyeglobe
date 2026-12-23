class_name Kit
## 建模小工具：材質、方塊、圓柱、文字牌。全部用程式產生，不需外部模型。

static var _mats := {}
static var low := false          # 低畫質（Quest／手機）：不用法線貼圖


## 純色材質
static func col(c: Color, rough := 0.8, metal := 0.0, key := "") -> StandardMaterial3D:
	var k := key if key != "" else "c%s_%.2f_%.2f" % [c.to_html(), rough, metal]
	if _mats.has(k):
		return _mats[k]
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = rough
	m.metallic = metal
	_mats[k] = m
	return m


## Poly Haven 照片材質（世界座標三面投影，不怕拉伸）
static func tex(name: String, scale := 0.5, tint := Color.WHITE, rough_mul := 1.0) -> StandardMaterial3D:
	var k := "t_%s_%.2f_%s_%.2f" % [name, scale, tint.to_html(), rough_mul]
	if _mats.has(k):
		return _mats[k]
	if Engine.get_main_loop().root.has_node("App") and Engine.get_main_loop().root.get_node("App").args.has("flat"):
		var avg := {"grass": Color(0.35, 0.45, 0.25), "cliff": Color(0.45, 0.42, 0.38), "concrete": Color(0.6, 0.6, 0.58),
			"plaster": Color(0.85, 0.83, 0.8), "pavers": Color(0.55, 0.52, 0.5), "leather": Color(0.4, 0.28, 0.2)}
		_mats[k] = col(avg.get(name, Color(0.6, 0.6, 0.6)) * tint, rough_mul)
		return _mats[k]
	var m := StandardMaterial3D.new()
	m.albedo_texture = load("res://assets/tex/%s_diff.jpg" % name)
	m.albedo_color = tint
	if not low and ResourceLoader.exists("res://assets/tex/%s_nor.jpg" % name):
		m.normal_enabled = true
		m.normal_texture = load("res://assets/tex/%s_nor.jpg" % name)
	if ResourceLoader.exists("res://assets/tex/%s_rough.jpg" % name):
		m.roughness_texture = load("res://assets/tex/%s_rough.jpg" % name)
	m.roughness = rough_mul
	m.uv1_triplanar = true
	m.uv1_world_triplanar = true
	m.uv1_scale = Vector3.ONE * scale
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	_mats[k] = m
	return m


static func glass(tint := Color(0.75, 0.88, 0.92, 0.22)) -> StandardMaterial3D:
	var k := "glass_" + tint.to_html()
	if _mats.has(k):
		return _mats[k]
	if Engine.get_main_loop().root.get_node("App").args.has("no-glass"):
		_mats[k] = col(Color(tint.r, tint.g, tint.b), 0.2)
		return _mats[k]
	var m := StandardMaterial3D.new()
	m.albedo_color = tint
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.roughness = 0.05
	m.metallic = 0.2
	m.metallic_specular = 0.9
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	_mats[k] = m
	return m


static func emit(c: Color, energy := 1.5) -> StandardMaterial3D:
	var k := "e_%s_%.1f" % [c.to_html(), energy]
	if _mats.has(k):
		return _mats[k]
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.emission_enabled = true
	m.emission = c
	m.emission_energy_multiplier = energy
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED if energy > 3.0 else BaseMaterial3D.SHADING_MODE_PER_PIXEL
	_mats[k] = m
	return m


## 方塊；center 為中心點；collide 時加靜態碰撞
static func box(parent: Node, size: Vector3, center: Vector3, mat: Material, collide := true, yaw := 0.0) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = mat
	mi.position = center
	mi.rotation.y = yaw
	parent.add_child(mi)
	if collide:
		var sb := StaticBody3D.new()
		var cs := CollisionShape3D.new()
		var sh := BoxShape3D.new()
		sh.size = size
		cs.shape = sh
		sb.add_child(cs)
		mi.add_child(sb)
	return mi


## 以兩個角點定義方塊（a 最小角、b 最大角）
static func span(parent: Node, a: Vector3, b: Vector3, mat: Material, collide := true) -> MeshInstance3D:
	return box(parent, (b - a).abs(), (a + b) * 0.5, mat, collide)


static func cyl(parent: Node, r: float, h: float, base: Vector3, mat: Material, collide := false, r_top := -1.0, segs := 24) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.bottom_radius = r
	cm.top_radius = r if r_top < 0.0 else r_top
	cm.height = h
	cm.radial_segments = segs
	cm.rings = 1
	mi.mesh = cm
	mi.material_override = mat
	mi.position = base + Vector3(0, h * 0.5, 0)
	parent.add_child(mi)
	if collide:
		var sb := StaticBody3D.new()
		var cs := CollisionShape3D.new()
		var sh := CylinderShape3D.new()
		sh.radius = maxf(r, r_top)
		sh.height = h
		cs.shape = sh
		sb.add_child(cs)
		mi.add_child(sb)
	return mi


static func sphere(parent: Node, r: float, center: Vector3, mat: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = r
	sm.height = r * 2.0
	sm.radial_segments = 24
	sm.rings = 12
	mi.mesh = sm
	mi.material_override = mat
	mi.position = center
	parent.add_child(mi)
	return mi


## 3D 文字（房間名牌等）
static func label(parent: Node, text: String, pos: Vector3, px := 64, color := Color(0.15, 0.15, 0.17), yaw := 0.0, outline := 0) -> Label3D:
	var l := Label3D.new()
	l.text = text
	l.font = load("res://assets/fonts/ui_font.tres")
	l.font_size = px
	l.pixel_size = 0.004
	l.modulate = color
	l.outline_size = outline
	l.outline_modulate = Color(1, 1, 1, 0.9)
	l.position = pos
	l.rotation.y = yaw
	l.double_sided = false
	l.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	parent.add_child(l)
	return l


## 室內名牌：木紋底板＋字
static func sign(parent: Node, text: String, pos: Vector3, yaw := 0.0, width := 2.4) -> void:
	var n := Node3D.new()
	n.position = pos
	n.rotation.y = yaw
	parent.add_child(n)
	box(n, Vector3(width, 0.42, 0.04), Vector3.ZERO, col(Color(0.36, 0.25, 0.16), 0.6), false)
	label(n, text, Vector3(0, 0, 0.025), 72, Color(0.98, 0.96, 0.9))


## 點光源（室內嵌燈）
static func light(parent: Node, pos: Vector3, energy := 1.0, range_m := 7.0, c := Color(1.0, 0.95, 0.86)) -> OmniLight3D:
	var l := OmniLight3D.new()
	l.position = pos
	l.light_energy = energy
	l.omni_range = range_m
	l.light_color = c
	l.shadow_enabled = false
	if Engine.get_main_loop().root.get_node("App").args.has("no-lights"):
		l.visible = false
	parent.add_child(l)
	return l


## 效能（Quest）：把不會動的小物件依「材質＋區塊」合併成少數網格，大幅減少繪製次數。
## skip 裡的節點（門、會發光的道具、唱盤、遊戲…）與其子節點不合併；有 meta 或腳本的節點也不合併。
## 碰撞體（StaticBody3D）保留原位，搬到 root 底下。
static func merge_static(root: Node3D, skip: Array, cell := 12.0) -> int:
	var groups := {}
	var victims: Array[MeshInstance3D] = []
	_collect(root, root, skip, groups, victims, cell)
	var keep_bodies := Node3D.new()
	keep_bodies.name = "MergedBodies"
	root.add_child(keep_bodies)
	var inv := root.global_transform.affine_inverse()
	for key in groups:
		var g: Dictionary = groups[key]
		if (g.list as Array).size() < 2:
			victims.erase(g.list[0])
			continue
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		for mi: MeshInstance3D in g.list:
			for s in mi.mesh.get_surface_count():
				st.append_from(mi.mesh, s, inv * mi.global_transform)
		var out := MeshInstance3D.new()
		out.mesh = st.commit()
		out.material_override = g.mat
		out.cast_shadow = g.list[0].cast_shadow
		out.name = "Merged"
		root.add_child(out)
	var n := 0
	for mi in victims:
		for c in mi.get_children():
			if c is StaticBody3D:
				var t: Transform3D = c.global_transform
				mi.remove_child(c)
				keep_bodies.add_child(c)
				c.global_transform = t
		mi.queue_free()
		n += 1
	return n


static func _collect(n: Node, root: Node3D, skip: Array, groups: Dictionary, victims: Array[MeshInstance3D], cell: float) -> void:
	if n != root and (n in skip or n is Panel3D or (n.get_script() != null) or n.get_meta_list().size() > 0):
		return
	if n is MeshInstance3D:
		var mi := n as MeshInstance3D
		var ok := mi.mesh is PrimitiveMesh and mi.material_override != null and mi.visible
		for c in mi.get_children():
			if not (c is StaticBody3D) or c.get_meta_list().size() > 0:
				ok = false
		if ok:
			var p := mi.global_position
			var key := "%d|%d|%d|%d" % [mi.material_override.get_instance_id(), floori(p.x / cell), floori(p.y / 4.5), floori(p.z / cell)]
			if not groups.has(key):
				groups[key] = {"mat": mi.material_override, "list": []}
			groups[key].list.append(mi)
			victims.append(mi)
			return
	for c in n.get_children():
		_collect(c, root, skip, groups, victims, cell)
