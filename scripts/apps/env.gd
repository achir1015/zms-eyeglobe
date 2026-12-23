extends AppPage
## 環境：太空觀測站／虛擬客廳，以及「通透模式」「偵測雙手」的使用／禁止。

func _ready() -> void:
	title("環境", "選擇背景，並決定通透模式與偵測雙手要使用或禁止。")
	_build()


var _box: Node


func refresh_perms() -> void:
	_redo(_box)


func _build() -> void:
	var box := Ui.vbox(body, 16)
	_box = box
	for m in preload("res://scripts/env.gd").modes():
		var on: bool = App.main.env.resolved(str(App.settings.env)) == m[0]
		var b := Ui.button(box, ("● " if on else "○ ") + m[1], func(): _choose(m[0]); _redo(box), 32)
		b.custom_minimum_size = Vector2(0, 96)
	preload("res://scripts/apps/settings.gd").add_switches(box, _redo.bind(box))


func _redo(box: Node) -> void:
	box.queue_free()
	_build()


func _choose(m: String) -> void:
	App.settings.env = m
	App.settings.env_base = m
	App.save()
	App.main.env.apply(m)
	App.main.refresh_pt_btn()
	Snd.play("click")
