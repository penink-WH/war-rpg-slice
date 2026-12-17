class_name FxHelper
## 特效生成工具

const HIT_SPARK := "res://scenes/fx/HitSpark.tscn"


static func spawn_hit_spark(tree: SceneTree, pos: Vector3) -> void:
	var ps: PackedScene = load(HIT_SPARK)
	if ps == null:
		return
	var fx := ps.instantiate() as Node3D
	# ★ 先入樹再設位置：未入樹讀 global_position（setter 內部讀
	#   global_transform）會刷 "!is_inside_tree" 錯誤（--script 局
	#   dash 段實測）。位置一律入樹後再釘。
	var scene := tree.current_scene
	if scene == null:
		# 場景尚未入樹（載入期）：掛到 root，enter_tree 時再搬進場景
		fx.tree_entered.connect(_reparent.bind(fx, tree), CONNECT_ONE_SHOT)
		tree.root.add_child(fx)
	else:
		scene.add_child(fx)
	fx.global_position = pos


static func _reparent(fx: Node, tree: SceneTree) -> void:
	var scene := tree.current_scene
	if scene != null and fx != null and fx.get_parent() != scene:
		fx.get_parent().remove_child(fx)
		scene.add_child(fx)
