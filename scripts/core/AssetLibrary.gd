extends Node
## 資源載入輔助：把 glb 模型塞進 ModelRoot（保留其動畫），避免場景檔重複內嵌大模型

const KNIGHT := "res://assets/models/characters/Knight.glb"
const MAGE := "res://assets/models/characters/Mage.glb"
const SKW := "res://assets/models/monsters/Skeleton_Warrior.glb"
const SKM := "res://assets/models/monsters/Skeleton_Mage.glb"


static func attach_model(root: Node3D, path: String) -> void:
	var ps: PackedScene = load(path)
	if ps == null:
		push_error("model not found: " + path)
		return
	var inst := ps.instantiate()
	root.add_child(inst)


static func instance(path: String) -> Node:
	var ps: PackedScene = load(path)
	return ps.instantiate() if ps != null else null
