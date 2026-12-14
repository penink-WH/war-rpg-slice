extends Node3D
## 生成系統：依配置在世界生成點生魔物、在場內放遺物（任務目標物）

@export var warrior_scene: PackedScene
@export var mage_scene: PackedScene
@export var relic_scene: PackedScene
@export var warriors := 4
@export var mages := 2
@export var relics := 3
## BOSS（亡靈將領）：場景 + 生成點（北門外，玩家出生點的對面）
@export var boss_scene: PackedScene
## BOSS 鎮守點：北側旗幟前（南門是玩家出生方向，遙遙相對）
@export var boss_pos := Vector3(0, 0.1, ARENA_SPAWN_Z)

const ARENA_SPAWN_Z := 4.2

var _world: Node3D = null
var _spawned := false
var _skip_monsters := 0
var _skip_relics := 0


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
	# 讀檔合併：跳過前 skip_monsters 隻（視為已擊殺）、只補剩下的聖物。
	# register_monster 會把 total 重新累加，因此讀檔對帳要先歸零。
	# 注意：BOSS 排在最後生成，存檔 killed <= 基礎敵數時 BOSS 照生，
	# killed > 基礎敵數代表含 BOSS，_spawn_boss 自行跳過。
	if _skip_monsters > 0 or _skip_relics > 0:
		GameManager.monsters_total = 0
		GameManager.monsters_alive = 0
	var total_mons := warriors + mages
	for k in range(mini(_skip_monsters, total_mons), total_mons):
		var is_warrior := k < warriors
		var pos := _far_point(points, k, player_pos)
		_spawn(warrior_scene if is_warrior else mage_scene, pos)
	for k in range(_skip_relics, relics):
		if relic_scene == null:
			break
		var r := relic_scene.instantiate()
		# 群組在進樹前設好（Godot 4.8 雷：運行動詞加群組不穩）
		r.add_to_group("relic")
		var ang := randf() * TAU
		var d := randf_range(1.5, 4.0)
		r.position = Vector3(cos(ang) * d, 0.6, sin(ang) * d)
		# 至少離玩家 1.5m：玩家出生點隨機漂移，貼身聖物會在進樹同幀被碰觸
		# 自動撿走，玩家根本看不到（smoke 偶發 relics<3 的根因）
		var pl2 := get_tree().get_first_node_in_group("player") as Node3D
		if pl2 != null:
			var flat := Vector3(r.position.x, 0.0, r.position.z)
			var pp := Vector3(pl2.global_position.x, 0.0, pl2.global_position.z)
			if flat.distance_to(pp) < 1.5:
				var away := flat - pp
				if away.length_squared() < 0.0001:
					away = Vector3(cos(ang), 0.0, sin(ang))
				r.position = (pp + away.normalized() * 1.5) + Vector3(0, 0.6, 0)
		get_parent().add_child(r)
	_spawn_boss()


## BOSS 生成：讀檔時若存檔總數已含 BOSS（>= 基礎敵數＋1）視為已擊殺，跳過。
## BOSS 不佔普通生成點、不参与 _spread（體型大、固定鎮守北門）。
func _spawn_boss() -> void:
	if boss_scene == null:
		return
	if _skip_monsters > warriors + mages:
		return
	var b := boss_scene.instantiate()
	if b == null or not (b is MonsterAI):
		if b != null:
			b.free()
		return
	b.position = boss_pos
	# 注入召喚場景（避免 BoneWarlord.tscn 反向引用 SkeletonWarrior.tscn）
	var st := b.get_node_or_null("StateMachine/Main")
	if st != null and warrior_scene != null:
		st.set("summon_scene", warrior_scene)
	get_parent().add_child(b)
	GameManager.register_monster(b)


## 讀檔後由 Main.gd 在 spawn_all() 前設定：跳過已擊殺怪物與已拾取聖物的數量
func set_skip_counts(skip_monsters: int, skip_relics: int) -> void:
	# 上限含 BOSS（總數 = warriors + mages + 1）
	_skip_monsters = clampi(skip_monsters, 0, warriors + mages + 1)
	_skip_relics = clampi(skip_relics, 0, relics)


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
	var m := ps.instantiate()
	if not (m is MonsterAI):
		# --script（headless test）模式下 class_name 不在全域命名空間，
		# `as MonsterAI` 會得到 null——改 duck-typing，只認 register 訊號路徑
		if m != null:
			m.free()
		return
	var mon := m as MonsterAI
	if mon == null:
		mon = m
	mon.position = _spread(pos) + Vector3(0, 0.1, 0)
	get_parent().add_child(mon)
	GameManager.register_monster(mon)
