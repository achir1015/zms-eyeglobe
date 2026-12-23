class_name AppPage
extends PanelContainer
## App 視窗共用：玻璃底、標題列、取得自己所在的 3D 面板與視線位置。

var body: VBoxContainer


func _init() -> void:
	add_theme_stylebox_override("panel", Ui.page_style(34))
	body = Ui.vbox(self, 16)


func title(t: String, sub := "") -> void:
	Ui.header(body, t, sub)


## 自己所在的 3D 視窗
func panel() -> Panel3D:
	var vp := get_viewport()
	if vp and vp.get_parent() is Panel3D:
		return vp.get_parent()
	return null


## 視線在本視窗上的位置（像素，相對於 ctl 的左上角）；沒有看著本視窗回傳 (-1,-1)
func gaze_in(ctl: Control) -> Vector2:
	var p := panel()
	if p == null or p.cursor.x < -50:
		return Vector2(-1, -1)
	return p.cursor - ctl.get_global_rect().position


## 視線方向與某個像素點方向的夾角（度）：用來算眼動誤差
func angle_to_px(ctl: Control, local: Vector2) -> float:
	var p := panel()
	if p == null:
		return 99.0
	var w := p.px_to_world(ctl.get_global_rect().position + local)
	return rad_to_deg(Eye.dir.angle_to((w - Eye.origin).normalized()))


func world_of(ctl: Control, local: Vector2) -> Vector3:
	var p := panel()
	return p.px_to_world(ctl.get_global_rect().position + local) if p else Vector3.ZERO
