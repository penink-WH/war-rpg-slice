class_name ModelHost
extends Node3D
## 把 glb 模型（含動畫）掛到本節點下，並在 ready 完成後把 AnimationPlayer 交給 owner 角色。
## 用 call_deferred 確保在父角色 _ready 之後執行。

@export var model_path := ""


func _ready() -> void:
	_attach.call_deferred()


func _attach() -> void:
	if model_path == "":
		return
	var ps: PackedScene = load(model_path)
	if ps == null:
		push_warning("ModelHost missing model: " + model_path)
		return
	var inst := ps.instantiate()
	add_child(inst)
	var ap := _find_anim_player(inst)
	var ch := get_parent()
	if ap != null and ch != null and "anim" in ch:
		ch.anim = ap
		if not ap.animation_finished.is_connected(ch._on_anim_finished):
			ap.animation_finished.connect(ch._on_anim_finished)
		if "play_state" in ch:
			ch.play_state(&"Idle", true)


func _find_anim_player(node: Node) -> AnimationPlayer:
	if node is AnimationPlayer:
		return node
	for c in node.get_children():
		var r := _find_anim_player(c)
		if r != null:
			return r
	return null
