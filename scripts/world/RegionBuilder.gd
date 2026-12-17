extends Node3D
## 程序化區域生成器（iter-34 世界骨架）。
## 用途：把「未模組化」的區域長成可走、可看、有地標的實模型空間
## （KayKit Dungeon／Kenney Fantasy Town 實素材，MISSION 鐵律：
## 不放純幾何佔位——地磚/牆/道具全部是帶貼圖 glb；地面底板沿用
## WorldBuilder 已驗證的「PlaneMesh 底板＋實地磚」慣例）。
##
## 模式（mode）：
## - outskirts 城門外圍：中央石磚廣場＋四面城牆（兩側城門通外界）、
##   廢墟屋舍（牆+屋頂）、柵欄街道、商隊殘骸、營地火堆、四角火炬
## - catacomb 地下墓穴：磁磚迷宮格（3x3 九宮格牆＋門洞）、石棺、
##   骨堆式碎石、火盆照明、中央石棺平台（低一階的高程層）
## - highlands 祭壇高地：三層階梯平台（高程層 2/3）、巨像柱陣、
##   火盆_ring、中央祭壇（後接 BOSS）
##
## 每區都產出：
## - exit_points：通往相鄰區的門口（WorldDirector 在這些位置放傳送門）
## - spawn_point：玩家抵達點
## - 邊界無形牆（玩家不掉出地圖）＋可行走 StaticBody 碰撞

const DUNGEON := "res://assets/models/environment/"
const RUINS := "res://assets/models/environment/ruins/"
const EPROPS := "res://assets/models/environment/props/"
const PROPS := "res://assets/models/props/"
const KS := 0.25

const FLOOR_TILE := DUNGEON + "floors/floor_tile_large.glb"
const FLOOR_TILE_ROCKS := DUNGEON + "floors/floor_tile_large_rocks.glb"
const FLOOR_DIRT := DUNGEON + "floors/floor_dirt_large.glb"
const FLOOR_WEEDS := DUNGEON + "floors/floor_dirt_small_weeds.glb"
const WALL := DUNGEON + "walls/wall.glb"
const WALL_BROKEN := DUNGEON + "walls/wall_broken.glb"
const WALL_CRACKED := DUNGEON + "walls/wall_cracked.glb"
const WALL_GATE := DUNGEON + "walls/wall_doorway.glb"
const WALL_HALF := DUNGEON + "walls/wall_half.glb"
const PILLAR := DUNGEON + "walls/pillar.glb"
const PILLAR_DEC := DUNGEON + "walls/pillar_decorated.glb"
const COLUMN := DUNGEON + "walls/column.glb"
const STAIRS := DUNGEON + "walls/stairs.glb"
const SARC_OBB := RUINS + "pillar-stone.glb"
const ROOF_GABLE := RUINS + "roof-gable.glb"
const ROOF_FLAT := RUINS + "roof-flat.glb"
const FENCE := RUINS + "fence.glb"
const FENCE_GATE := RUINS + "fence-gate.glb"
const FENCE_BROKEN := RUINS + "fence-broken.glb"
const ROCK_S := RUINS + "rock-small.glb"
const ROCK_L := RUINS + "rock-large.glb"
const ROCK_W := RUINS + "rock-wide.glb"
const TREE := RUINS + "tree.glb"
const TREE_C := RUINS + "tree-crooked.glb"
const BARREL := EPROPS + "barrel_large.glb"
const CRATES := EPROPS + "crates_stacked.glb"
const BOX_L := EPROPS + "box_large.glb"
const TORCH := PROPS + "torch_lit.glb"

## 區邊長（可行走）與半邊
const SIDE := 72.0
const HALF := SIDE / 2.0

@export var mode: StringName = &"outskirts"
## 本區常駐敵人佈防（iter-35 多區化）：id → 數量。
## 慣例 id："warrior"／"mage"（由外部注入場景後實例化）。
## 空＝本區無常駐敵。數值來源在 resources/regions/*.tres（資料驅動鐵律），
## WorldDirector 進區後呼叫 apply_enemy_config() 灌入。
@export var enemy_counts := {}
## 本區聖物數（同上，WorldDirector 注入；0＝本區不放聖物）
@export var relic_count := 0
## 外部注入：敵人 id → 場景（WorldDirector 統一持有，区域不反向引用角色場景）
var enemy_scenes := {}
var relic_scene: PackedScene = null

var exit_points := {}  # neighbor_id(StringName) -> Vector3 門口位置（本區座標）
var spawn_at := Vector3(0, 0.1, 0)
var prop_count := 0
## 本區佈防已點火旗標（WorldDirector 注入配置後才生成，只生成一次）
var _ambush_pending := false
var _ambush_started := false

@onready var terrain_root: Node3D = $Terrain
@onready var props_root: Node3D = $Props


func get_exit_points() -> Dictionary:
	return exit_points


func get_spawn_point() -> Vector3:
	return spawn_at


## WorldDirector 進區後注入佈防配置（.tres 資料 → 場景引用）。
## 注入後下一幀生成（_process 旗標）——注入當下 _ready 拼場可能未完成，
## 且等一幀讓碰撞體進物理空間，怪才不會陷進地裡。
func apply_enemy_config(counts: Dictionary, scenes: Dictionary, n_relics: int, r_scene: PackedScene) -> void:
	enemy_counts = counts
	enemy_scenes = scenes
	relic_count = n_relics
	relic_scene = r_scene
	_ambush_pending = true


## 可用的非出生點位置（離 spawn 至少 8m：玩家剛落地不被貼臉）
func _ambush_spots() -> Array[Vector3]:
	var spots: Array[Vector3] = []
	for r in range(3):
		for k in range(8):
			var ang := TAU * k / 8.0 + r * 0.4
			var d := 14.0 + r * 9.0
			var p := Vector3(cos(ang) * d, 0.1, sin(ang) * d)
			if absf(p.x) > HALF - 6.0 or absf(p.z) > HALF - 6.0:
				continue
			if p.distance_to(spawn_at) < 8.0:
				continue
			# 避開門口（WorldDirector 在 exit_points 放傳送門拱門，怪不要堵門）
			var near_exit := false
			for ex in exit_points.values():
				if p.distance_to(ex as Vector3) < 5.0:
					near_exit = true
					break
			if near_exit:
				continue
			spots.append(p)
	return spots


func _process(_delta: float) -> void:
	if not _ambush_pending or _ambush_started:
		return
	_ambush_started = true
	# ★ 等地形本體進樹再生成佈防（iter-35 踩坑）：注入比 builder._ready 早一幀，
	# 若本幀就生成，怪的 _ready 會搶在 CharacterBase 的 _ready 之前——
	# 群組/碰撞尚未初始化，清點與 AI 全亂
	if get_child_count() < 3:
		return
	_spawn_ambush()


## 常駐敵人生成：挂本區 props_root 下（切區連區域 free，零跨區殘留）。
## 記帳契約（iter-35）：佈防怪「不逐隻 register」——數量由 SpawnSystem 開局
## 一次性灌進 monsters_total（grant_offregion_totals），死亡走區外殲滅帳
## （MonsterDieState 依 meta ambush_region 分流）。
func _spawn_ambush() -> void:
	var spots := _ambush_spots()
	var idx := 0
	for eid in enemy_counts.keys():
		var ps: PackedScene = enemy_scenes.get(eid)
		if ps == null:
			continue
		var n := int(enemy_counts[eid])
		for k in range(n):
			var m := ps.instantiate() as Node3D
			if m == null:
				continue
			m.position = spots[idx % spots.size()] + Vector3(
				randf_range(-1.2, 1.2), 0.0, randf_range(-1.2, 1.2))
			# 標記「誰生成的」：MonsterDieState 死亡時走區外殲滅帳
			# （區外怪的數量由 SpawnSystem 開局一次性灌進 monsters_total，
			# 不做逐隻 register——register 讓 total 隨進區漂移，iter-35 踩坑）
			m.set_meta("ambush_region", String(mode))
			# ★ 世代章（iter-35 踩坑 alive=16）：蓋「生成時刻」的章——
			# 本區怪在場但未 register，切區/換場 free 觸發的 exit 死亡帳
			# 若無章或章不過期，會被新局誤認，alive 扣穿、slain 灌水。
			# take_offregion_kill(char) 驗章：換代後章值過期自動忽略
			GameManager.stamp_monster(m)
			props_root.add_child(m)
			idx += 1
	# 區內聖物（全圖收集目標分佈各區）
	if relic_scene != null and relic_count > 0:
		for k in range(relic_count):
			var r := relic_scene.instantiate()
			if r == null:
				continue
			r.add_to_group("relic")
			r.set_meta("ambush_region", String(mode))
			# 區外聖物進場：從 GameManager 的區外靜態額移入場上帳（去重在 GM 內）
			GameManager.note_offregion_relic_spawned(r)
			var ang := TAU * k / maxf(1.0, float(relic_count)) + 0.7
			var d := 12.0 + 6.0 * (k % 3)
			var pos := Vector3(cos(ang) * d, 0.6, sin(ang) * d)
			if absf(pos.x) > HALF - 5.0 or absf(pos.z) > HALF - 5.0:
				pos = Vector3(cos(ang) * 10.0, 0.6, sin(ang) * 10.0)
			if Vector2(pos.x, pos.z).distance_to(Vector2(spawn_at.x, spawn_at.z)) < 6.0:
				pos = pos.normalized() * 10.0 + Vector3(0, 0.6 - pos.y, 0)
				pos.y = 0.6
			r.position = pos
			props_root.add_child(r)


func _ready() -> void:
	seed(0x51A0 + hash(mode))  # 每個 mode 固定種子：每次載入同一個世界
	match mode:
		&"outskirts":
			_build_outskirts()
		&"catacomb":
			_build_catacomb()
		&"highlands":
			_build_highlands()
		_:
			push_warning("RegionBuilder 未知 mode: " + String(mode))


# ============================================================ 工具

func _add_model(parent: Node, path: String, pos: Vector3, rot_y := 0.0, scale_v := 1.0) -> Node3D:
	var ps: PackedScene = load(path)
	if ps == null:
		push_warning("missing model " + path)
		return null
	var n := ps.instantiate() as Node3D
	if n == null:
		return null
	n.position = pos
	n.rotation.y = rot_y
	if scale_v != 1.0:
		n.scale = Vector3.ONE * scale_v
	parent.add_child(n)
	prop_count += 1
	return n


func _add_ground_plate(color: Color, y := 0.0) -> void:
	var plate := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(SIDE + 6, SIDE + 6)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.roughness = 1.0
	plate.material_override = mat
	plate.mesh = plane
	plate.position = Vector3(0, y + 0.02, 0)
	terrain_root.add_child(plate)


func _add_floor_collision(y := 0.0) -> void:
	var body := StaticBody3D.new()
	body.collision_layer = 1
	var col := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(SIDE + 4, 0.5, SIDE + 4)
	col.shape = shape
	col.position = Vector3(0, y - 0.25, 0)
	body.add_child(col)
	terrain_root.add_child(body)


func _add_invisible_wall(pos: Vector3, size_x: float, size_z: float, height := 4.0) -> void:
	var body := StaticBody3D.new()
	body.collision_layer = 1
	body.position = pos
	var col := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(size_x, height, size_z)
	col.shape = shape
	body.add_child(col)
	terrain_root.add_child(body)


func _add_box_collision(pos: Vector3, size: Vector3, rot_y := 0.0) -> void:
	var body := StaticBody3D.new()
	body.collision_layer = 1
	body.position = pos
	body.rotation.y = rot_y
	var col := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	col.shape = shape
	body.add_child(col)
	terrain_root.add_child(body)


## 沿直線鋪一排牆（實牆模型＋碰撞）。gap_at 是破口中心（±1.2m 不放牆）。
func _wall_run(from: Vector3, to: Vector3, gap_at := Vector3.INF, wall_path := WALL,
		scale_v := 1.0, with_collision := true) -> void:
	var seg := to - from
	var length := seg.length()
	if length < 0.5:
		return
	var dir := seg / length
	# ★ iter-38c 修復：方向在 XZ 平面（dir.y 恆 0），舊式
	#   Vector2(dir.x, dir.y).angle() + PI/2 讓沿 X 的牆（南北牆／
	#   城門那面與對面）全轉 90°、沿 Z 的碰巧對。
	#   正確 yaw（Godot 右手系）：atan2(-dir.z, dir.x)——沿 X：0；沿 Z：∓PI/2。
	var rot := atan2(-dir.z, dir.x)
	var step := 4.0 * scale_v
	var n := int(length / step)
	for i in n + 1:
		var t := minf(float(i) * step, length)
		var p: Vector3 = from + dir * t
		if gap_at.x > -900.0 and p.distance_to(gap_at) < 2.2:
			continue
		var model := wall_path
		if randf() < 0.22:
			model = WALL_BROKEN if randf() < 0.6 else WALL_CRACKED
		_add_model(props_root, model, Vector3(p.x, 0, p.z), rot, scale_v)
		if with_collision:
			# 碰撞盒（預設長邊沿 X）與模型同一個 yaw，才不會斜 90°
			_add_box_collision(
				Vector3(p.x, 1.0 * scale_v, p.z),
				Vector3(4.0 * scale_v, 2.0 * scale_v, 0.5), rot)


## 鋪一片 SIDE×SIDE 的地磚（實地磚 glb，稀疏網格＋底板兜底）
func _tile_ground(main_path: String, alt_path: String, alt_p := 0.3) -> void:
	# 地磚 4m 制原尺寸鋪（不縮 0.25，72m 區用大磚才不致 3249 個物件）
	for x in range(int(-HALF), int(HALF) + 1, 4):
		for z in range(int(-HALF), int(HALF) + 1, 4):
			var path := alt_path if randf() < alt_p else main_path
			_add_model(terrain_root, path, Vector3(x, 0, z), 0.0, 1.0)


func _add_torch(pos: Vector3, scale_v := 1.6) -> void:
	_add_model(props_root, TORCH, pos, 0.0, scale_v)
	var light := OmniLight3D.new()
	light.position = pos + Vector3(0, 1.8 * scale_v * 0.6, 0)
	light.light_color = Color(1.0, 0.55, 0.2)
	light.omni_range = 5.0
	light.shadow_enabled = false
	props_root.add_child(light)


# ============================================================ 城門外圍

func _build_outskirts() -> void:
	spawn_at = Vector3(0, 0.1, 0)
	_add_ground_plate(Color(0.38, 0.34, 0.27))
	_tile_ground(FLOOR_DIRT, FLOOR_WEEDS, 0.35)
	_add_floor_collision()
	# 中央石磚廣場 24m（集市）
	for x in range(-12, 13, 4):
		for z in range(-12, 13, 4):
			_add_model(terrain_root, FLOOR_TILE if (x + z) % 8 == 0 else FLOOR_TILE_ROCKS,
				Vector3(x, 0.01, z), 0.0, 1.0)
	# 四面城牆（各留一個城門 = 區入口，接 WorldDirector 傳送門）
	var g := HALF - 1.0
	var gates := {
		&"arena": Vector3(0, 0, g),
		&"catacomb": Vector3(-g, 0, 0),
		&"highlands": Vector3(g, 0, 0),
	}
	_wall_run(Vector3(-g, 0, -g), Vector3(g, 0, -g))
	for id in gates:
		var gp: Vector3 = gates[id]
		if absf(gp.z) > absf(gp.x):
			# 南北牆：以門口為界分兩段
			var zz := signf(gp.z) * g
			_wall_run(Vector3(-g, 0, zz), Vector3(gp.x - 2.5, 0, zz))
			_wall_run(Vector3(gp.x + 2.5, 0, zz), Vector3(g, 0, zz))
		else:
			var xx := signf(gp.x) * g
			_wall_run(Vector3(xx, 0, -g), Vector3(xx, 0, gp.y - 2.5))
			_wall_run(Vector3(xx, 0, gp.y + 2.5), Vector3(xx, 0, g))
		_add_model(props_root, WALL_GATE, gp, PI / 2.0 if absf(gp.x) > absf(gp.z) else 0.0, 1.6)
		_add_torch(gp + Vector3(2.5, 0, 0))
		_add_torch(gp + Vector3(-2.5, 0, 0))
		exit_points[id] = gp
	# 無形邊界牆（城門缺口由 4m 段牆留空，但玩家仍不能走出 SIDE 外）
	for i in range(int(-HALF), int(HALF) + 1, 4):
		for side in [-HALF, HALF]:
			_add_invisible_wall(Vector3(i, 2, side), 4.0, 0.6)
			_add_invisible_wall(Vector3(side, 2, i), 0.6, 4.0)
	# 廢墟屋舍（東北區：四面斷牆＋山牆屋頂）
	for h in range(3):
		var hx := 16.0 + h * 9.0
		var hz := -26.0 - h * 4.0
		_wall_run(Vector3(hx, 0, hz), Vector3(hx + 7, 0, hz), Vector3.INF, WALL, 0.6, false)
		_wall_run(Vector3(hx, 0, hz - 6), Vector3(hx, 0, hz), Vector3.INF, WALL_BROKEN, 0.6, false)
		_add_model(props_root, ROOF_GABLE, Vector3(hx + 3.5, 1.1, hz - 3), 0.0, 0.9)
		_add_box_collision(Vector3(hx + 3.5, 0.8, hz - 3), Vector3(8, 1.6, 7))
	# 柵欄街道（西側商隊路線）＋商隊殘骸
	for i in range(-6, 7):
		var fz := float(i) * 3.0
		var fp := FENCE if randf() > 0.3 else FENCE_BROKEN
		_add_model(props_root, fp, Vector3(-15, 0, fz), PI / 2.0, 1.2)
	_add_model(props_root, FENCE_GATE, Vector3(-15, 0, -12), PI / 2.0, 1.3)
	for c in 4:
		_add_model(props_root, CRATES, Vector3(-11 + (c % 2) * 2.4, 0, -20 + c * 3.0), randf() * 0.6, 1.3)
	_add_model(props_root, BARREL, Vector3(-9, 0, -14), 0.0, 1.3)
	_add_model(props_root, BOX_L, Vector3(-12.6, 0, -16), 0.4, 1.2)
	# 城外營地（南區）：火堆＋木箱桶
	for b in 3:
		_add_model(props_root, BARREL, Vector3(8 + b * 2.2, 0, 22), randf() * TAU, 1.2)
	_add_model(props_root, CRATES, Vector3(12, 0, 24), 0.3, 1.3)
	_add_torch(Vector3(10, 0, 20), 1.8)
	# 樹與岩（外圈自然帶）
	for i in 26:
		var ang := randf() * TAU
		var d := randf_range(28, HALF - 4)
		var pick: String = [TREE, TREE_C, ROCK_L, ROCK_W][randi() % 4]
		_add_model(props_root, pick, Vector3(cos(ang) * d, 0, sin(ang) * d),
			randf() * TAU, randf_range(0.9, 1.4))
	# 广场火炬四角
	for sx in [-8.0, 8.0]:
		for sz in [-8.0, 8.0]:
			_add_torch(Vector3(sx, 0, sz))


# ============================================================ 地下墓穴

func _build_catacomb() -> void:
	spawn_at = Vector3(0, 0.1, 30)
	_add_ground_plate(Color(0.2, 0.18, 0.16))
	_tile_ground(FLOOR_TILE, FLOOR_TILE_ROCKS, 0.3)
	_add_floor_collision()
	var g := HALF - 1.0
	# 九宮格迷宮牆（3x3 房間，隔牆留門洞）
	var cell := 20.0
	for r in 3:
		for c in 3:
			var cx := -20.0 + c * cell
			var cz := -20.0 + r * cell
			# 每房間兩面牆，門洞隨機；外圈由邊界牆補
			if c < 2:
				var gap_v := cz + (cell * 0.5 if randf() < 0.5 else cell * 0.25)
				_wall_run(Vector3(cx + cell / 2.0, 0, cz - cell / 2.0 + 2),
					Vector3(cx + cell / 2.0, 0, cz + cell / 2.0 - 2),
					Vector3(cx + cell / 2.0, 0, gap_v), WALL, 1.0)
			if r < 2:
				var gap_h := cx + (cell * 0.5 if randf() < 0.5 else cell * 0.75)
				_wall_run(Vector3(cx - cell / 2.0 + 2, 0, cz + cell / 2.0),
					Vector3(cx + cell / 2.0 - 2, 0, cz + cell / 2.0),
					Vector3(gap_h, 0, cz + cell / 2.0), WALL, 1.0)
	# 三面封閉牆＋南面出生牆留門（出生區在 z>20）
	_wall_run(Vector3(-g, 0, -g), Vector3(g, 0, -g))
	_wall_run(Vector3(-g, 0, -g), Vector3(-g, 0, g))
	_wall_run(Vector3(g, 0, -g), Vector3(g, 0, g))
	# 出入口：南門=回城門外圍（出生區正對，直線可走）；東門=通祭壇高地，
	# 開在出生區同側牆（z=+30，與南門同房間），避免穿未開洞的隔牆
	_wall_run(Vector3(-g, 0, g), Vector3(-2.5, 0, g), Vector3.INF, WALL, 1.0, false)
	_wall_run(Vector3(2.5, 0, g), Vector3(g, 0, g), Vector3.INF, WALL, 1.0, false)
	_add_model(props_root, WALL_GATE, Vector3(0, 0, g), 0.0, 1.6)
	_add_model(props_root, WALL_GATE, Vector3(g, 0, 30.0), PI / 2.0, 1.6)
	exit_points[&"outskirts"] = Vector3(0, 0, g)
	exit_points[&"highlands"] = Vector3(g, 0, 30.0)
	# 無形邊界
	for i in range(int(-HALF), int(HALF) + 1, 4):
		for side in [-HALF, HALF]:
			_add_invisible_wall(Vector3(i, 2, side), 4.0, 0.6)
			_add_invisible_wall(Vector3(side, 2, i), 0.6, 4.0)
	# 石棺（每房間 1-2 個，帶碰撞）
	var rooms := [Vector2(-20, -20), Vector2(0, -20), Vector2(20, -20),
		Vector2(-20, 0), Vector2(0, 0), Vector2(20, 0),
		Vector2(-20, 20), Vector2(0, 20), Vector2(20, 20)]
	for ridx in rooms.size():
		var rc: Vector2 = rooms[ridx]
		var n := 1 + (ridx % 2)
		for s in n:
			var pos := Vector3(rc.x + randf_range(-5, 5), 0, rc.y + randf_range(-5, 5))
			if pos.distance_to(spawn_at) < 6.0:
				continue
			_add_model(props_root, SARC_OBB, pos, randf() * TAU, randf_range(1.6, 2.2))
			_add_box_collision(pos + Vector3(0, 0.6, 0), Vector3(1.2, 1.2, 2.6))
	# 火盆沿走廊（照明＋地標）
	for i in range(-2, 3):
		_add_torch(Vector3(float(i) * 10, 0, -10), 1.4)
		_add_torch(Vector3(float(i) * 10, 0, 10), 1.4)
	_add_torch(Vector3(0, 0, 0), 2.0)
	# 中央下沈式石台（高程層變化：0.5m 台階可走上去）
	_add_model(props_root, PILLAR_DEC, Vector3(0, 0.5, 0), 0.0, 1.0)
	_add_box_collision(Vector3(0, 0.25, 0), Vector3(6, 0.5, 6))
	for sx in range(-2, 3, 4):
		_add_model(props_root, STAIRS, Vector3(float(sx), 0, 3.4), PI, 0.6)
	# 骨堆（碎石散布）
	for i in 20:
		_add_model(props_root, ROCK_S,
			Vector3(randf_range(-HALF + 4, HALF - 4), 0, randf_range(-HALF + 4, HALF - 4)),
			randf() * TAU, randf_range(0.5, 0.9))


# ============================================================ 祭壇高地

func _build_highlands() -> void:
	spawn_at = Vector3(0, 0.1, 30)
	_add_ground_plate(Color(0.33, 0.28, 0.24))
	_tile_ground(FLOOR_TILE, FLOOR_DIRT, 0.35)
	_add_floor_collision()
	var g := HALF - 1.0
	# 出生平台（z>20）→ 三層階梯抬升到中央祭壇（高程層 1/2/3）
	# 層 1：外圈石牆環（留南門）
	_wall_run(Vector3(-g, 0, -g), Vector3(g, 0, -g))
	_wall_run(Vector3(-g, 0, -g), Vector3(-g, 0, g), Vector3(-g, 0, 26))
	_wall_run(Vector3(g, 0, -g), Vector3(g, 0, g), Vector3(g, 0, 26))
	_add_model(props_root, WALL_GATE, Vector3(0, 0, g), 0.0, 1.8)
	_add_model(props_root, WALL_GATE, Vector3(0, 0, -g), 0.0, 1.6)
	# 西門（z=+30，接地下墓穴東門）：西牆此處開洞
	_wall_run(Vector3(-g, 0, -g), Vector3(-g, 0, 27.5), Vector3.INF, WALL, 1.0, false)
	_wall_run(Vector3(-g, 0, 32.5), Vector3(-g, 0, g), Vector3.INF, WALL, 1.0, false)
	_add_model(props_root, WALL_GATE, Vector3(-g, 0, 30.0), PI / 2.0, 1.6)
	exit_points[&"outskirts"] = Vector3(0, 0, g)
	exit_points[&"catacomb"] = Vector3(-g, 0, 30.0)
	for i in range(int(-HALF), int(HALF) + 1, 4):
		for side in [-HALF, HALF]:
			_add_invisible_wall(Vector3(i, 2, side), 4.0, 0.6)
			_add_invisible_wall(Vector3(side, 2, i), 0.6, 4.0)
	# 巨像柱陣（兩側各 6 根，夾出主道）
	for k in 6:
		var zz := -18.0 + k * 8.0
		for sx in [-6.0, 6.0]:
			_add_model(props_root, PILLAR, Vector3(sx, 0, zz), 0.0, 3.2)
			_add_box_collision(Vector3(sx, 2, zz), Vector3(1.2, 4, 1.2))
	# 階梯層 2（0.8m 台）與層 3（1.6m 台）——實心盒碰撞＋樓梯模型可走
	# （Godot 不支援 for (a,b) in 元組解構，實測 Parse Error → 索引取值）
	for tier in [[0.8, 16.0], [1.6, 9.0]]:
		var lvl: float = tier[0]
		var half_extent: float = tier[1]
		_add_box_collision(Vector3(0, lvl / 2.0, -6.0),
			Vector3(half_extent * 2.0 + 8, lvl, half_extent * 2.0 + 8))
		var plate := MeshInstance3D.new()
		var pm := PlaneMesh.new()
		pm.size = Vector2(half_extent * 2.0 + 8, half_extent * 2.0 + 8)
		var mat := StandardMaterial3D.new()
		mat.albedo_color = Color(0.45, 0.4, 0.34) if lvl < 1.2 else Color(0.5, 0.45, 0.38)
		mat.roughness = 1.0
		plate.material_override = mat
		plate.mesh = pm
		plate.position = Vector3(0, lvl + 0.01, -6.0)
		terrain_root.add_child(plate)
	# 上台階（南北各一組）
	for lvl in [0.8, 1.6]:
		var front := -6.0 + (16.0 if lvl < 1.2 else 9.0) + 2.0
		_add_model(props_root, STAIRS, Vector3(0, lvl - 0.8, front), PI, 1.1)
	# 中央祭壇（高程層 3 頂點）＋四火盆
	_add_model(props_root, PILLAR_DEC, Vector3(0, 1.6, -6.0), 0.0, 2.2)
	for sx in [-4.0, 4.0]:
		for sz in [-10.0, -2.0]:
			_add_torch(Vector3(sx, 1.6, sz), 1.8)
	# 山岩與歪樹環繞（高地邊界）
	for i in 22:
		var ang := randf() * TAU
		var d := randf_range(26, HALF - 4)
		var pick: String = [ROCK_L, ROCK_W, TREE_C][randi() % 3]
		_add_model(props_root, pick, Vector3(cos(ang) * d, 0, sin(ang) * d),
			randf() * TAU, randf_range(0.9, 1.5))
