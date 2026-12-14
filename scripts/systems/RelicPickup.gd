extends Area3D
## 遺物（任務目標）：靠近按 F 或碰觸即收集。用 Kenney 模型 + 旋轉 + 光暈。

@export var pickup_name := "Ancient Relic"
var _bob_t := 0.0
var _collected := false


func _ready() -> void:
	collision_layer = 0
	collision_mask = 2
	area_entered.connect(_on_touch)
	body_entered.connect(_on_touch_body)
	_build_visual()


func _build_visual() -> void:
	var ps: PackedScene = load("res://assets/models/props/shield_badge.gltf")
	if ps != null:
		var m := ps.instantiate()
		m.position = Vector3(0, 0.7, 0)
		m.scale = Vector3(0.5, 0.5, 0.5)
		add_child(m)
	var glow := OmniLight3D.new()
	glow.light_color = Color(0.4, 0.8, 1.0)
	glow.omni_range = 3.0
	glow.position = Vector3(0, 0.8, 0)
	add_child(glow)
	var col := CollisionShape3D.new()
	var shape := SphereShape3D.new()
	shape.radius = 0.9
	col.shape = shape
	add_child(col)


func _process(delta: float) -> void:
	_bob_t += delta
	rotation.y += delta * 1.2
	position.y = 0.6 + sin(_bob_t * 2.0) * 0.12


func _on_touch(_a: Area3D) -> void:
	_collect()


func _on_touch_body(_b: Node3D) -> void:
	_collect()


func _collect() -> void:
	if _collected:
		return
	_collected = true
	# 先摘出群組再報帳：勝利檢查以 "relic" 群組清點為準，避免計到正消失的這顆
	remove_from_group("relic")
	GameManager.on_relic_collected(pickup_name)
	# 位置要在釋放前取：body/area 訊號可能在父節點 queue_free 之後才送達
	# （此時本節點已不在樹上，global_position 會報錯）
	var pos := global_position if is_inside_tree() else position
	Sfx.play_at(&"pickup", pos, -2.0)
	var fx: PackedScene = load("res://scenes/fx/HitSpark.tscn")
	if fx != null and is_inside_tree():
		var inst := fx.instantiate()
		var sc := get_tree().current_scene
		if sc != null:
			sc.add_child(inst)
		inst.global_position = pos
	queue_free()
