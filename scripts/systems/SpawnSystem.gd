extends Node3D
## 生成系統：依配置在世界生成點生魔物、在場內放遺物（任務目標物）

@export var warrior_scene: PackedScene
@export var mage_scene: PackedScene
@export var relic_scene: PackedScene
@export var warriors := 4
@export var mages := 2
@export var relics := 3

var _world: Node3D = null
var _spawned := false


func _ready() -> void:
	_world = get_node_or_null("../World")


func spawn_all() -> void:
	if _spawned or _world == null:
		return
	_spawned = true
	_used_points.clear()
	var points: Array[Vector3] = _world.call("spawn_points")
	var player_pos := Vector3.ZERO
	var pl := get_tree().get_first_node_in_group("player") as Node3D
	if pl != null:
		player_pos = pl.global_position
	var i := 0
	for n in warriors:
		var pos := _far_point(points, i, player_pos)
		_spawn(warrior_scene, pos)
		i += 1
	for n in mages:
		var pos := _far_point(points, i, player_pos)
		_spawn(mage_scene, pos)
		i += 1
	# 遺物放場內隨機位置
	for n in relics:
		if relic_scene == null:
			break
		var r := relic_scene.instantiate()
		var ang := randf() * TAU
		var d := randf_range(1.5, 4.0)
		r.position = Vector3(cos(ang) * d, 0.6, sin(ang) * d)
		get_parent().add_child(r)


## 從生成點挑離玩家最遠的候选（避免出生被圍毆）
func _far_point(points: Array[Vector3], idx: int, from: Vector3) -> Vector3:
	if points.is_empty():
		return Vector3(randf_range(-3, 3), 0, randf_range(-3, 3))
	var best := points[idx % points.size()]
	var best_d := -1.0
	for k in range(points.size()):
		var p := points[(idx + k * 5) % points.size()]
		var d := p.distance_squared_to(from)
		if d > best_d:
			best_d = d
			best = p
	return best


var _used_points: Array[Vector3] = []


func _spread(pos: Vector3) -> Vector3:
	# 同生成點的多隻怪要錯開（至少 1.2m），否則模型互相重疊
	var p := pos
	var guard := 0
	while guard < 24:
		var clash := false
		for u in _used_points:
			if p.distance_to(u) < 1.2:
				clash = true
				break
		if not clash:
			break
		p += Vector3(randf_range(-1, 1), 0, randf_range(-1, 1))
		p.x = clampf(p.x, -6.0, 6.0)
		p.z = clampf(p.z, -6.0, 6.0)
		guard += 1
	_used_points.append(p)
	return p


func _spawn(ps: PackedScene, pos: Vector3) -> void:
	if ps == null:
		return
	var m := ps.instantiate() as MonsterAI
	if m == null:
		return
	m.position = _spread(pos) + Vector3(0, 0.1, 0)
	get_parent().add_child(m)
	GameManager.register_monster(m)
