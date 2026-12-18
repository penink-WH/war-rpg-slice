extends Node3D
## 世界裝配器：程序化拼裝 KayKit/Kenney 實模型成中世紀戰場遺跡。
## 模型本體都有貼圖與細節；這裡只負責擺位與碰撞。
## 尺度基準（實測包圍盒，KayKit Dungeon Remastered 為 1 單位=1 公尺的 4x 資產）：
##   角色約 1.7 高，牆/柱 8 高、4 寬、1 厚；地磚 4x4。
## 因此世界整體縮到 0.25：牆變成 2 高，第三人稱相機不會被遮死。
## 角色活動圈（中央半徑約 9）內只放低矮物件。

const DUNGEON := "res://assets/models/environment/"
const RUINS := "res://assets/models/environment/ruins/"
const PROPS := "res://assets/models/props/"
const EPROPS := "res://assets/models/environment/props/"

## KayKit dungeon 资产（4 公尺制）→ 0.25 縮成 1 公尺制
const KS := 0.25

const FLOOR_TILE := DUNGEON + "floors/floor_dirt_large.glb"
const FLOOR_ROCKY := DUNGEON + "floors/floor_dirt_large_rocky.glb"
const FLOOR_WEEDS := DUNGEON + "floors/floor_dirt_small_weeds.glb"
const WALL := DUNGEON + "walls/wall.glb"
const WALL_BROKEN := DUNGEON + "walls/wall_broken.glb"
const WALL_HALF := DUNGEON + "walls/wall_half.glb"
const WALL_GATE := DUNGEON + "walls/wall_doorway.glb"
const PILLAR := DUNGEON + "walls/pillar.glb"

## 縮放後：牆 1m 高、1m 寬、0.25m 厚；地磚 1x1
const WALL_W := 4.0 * KS
const WALL_T := 1.0 * KS
const WALL_H_FULL := 4.0 * KS

const ARENA_RADIUS := 6.0
const WORLD_HALF := 9.0

@onready var terrain_root: Node3D = $Terrain
@onready var props_root: Node3D = $Props

var _spawn_points: Array[Vector3] = []


func spawn_points() -> Array[Vector3]:
	return _spawn_points


func _ready() -> void:
	_build_ground()
	_build_arena()
	_build_outer_ruins()
	_scatter_props()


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
	return n


func _build_ground() -> void:
	# 先鋪一整片底板（無縫 PlaneMesh）：選單背景等低角度鏡頭不會看到磚縫透光
	var plate := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(24, 24)
	var plate_mat := StandardMaterial3D.new()
	plate_mat.albedo_color = Color(0.42, 0.36, 0.28)
	plate_mat.roughness = 1.0
	plate.material_override = plate_mat
	plate.mesh = plane
	plate.position = Vector3(0, 0.02, 0)
	terrain_root.add_child(plate)
	# 地磚 4x4 單位 × 0.25 = 1x1 公尺；鋪 22x22（世界 ±11）
	for x in range(-9, 10):
		for z in range(-9, 10):
			var r := randf()
			# 大磚 4x4 鋪滿；小草磚 2x2 只補四分格，整格留給大磚避免縫隙
			if r < 0.82:
				var path := FLOOR_TILE if r < 0.55 else FLOOR_ROCKY
				_add_model(terrain_root, path, Vector3(x, 0, z), randf() * TAU, KS)
			else:
				for qx in 2:
					for qz in 2:
						_add_model(terrain_root, FLOOR_WEEDS,
							Vector3(x - 0.5 + qx * 0.5, 0, z - 0.5 + qz * 0.5), randf() * TAU, KS)
	# 整片地板一個 StaticBody
	var floor_body := StaticBody3D.new()
	floor_body.collision_layer = 1
	var fcol := CollisionShape3D.new()
	var fshape := BoxShape3D.new()
	fshape.size = Vector3(19, 0.5, 19)
	fcol.shape = fshape
	fcol.position = Vector3(0, -0.25, 0)
	floor_body.add_child(fcol)
	terrain_root.add_child(floor_body)
	# 無形圍牆防止走出世界（純碰撞、不佔視覺）。南側留 3m 門口接城外傳送門。
	for i in range(-9, 10, 2):
		for side in [-WORLD_HALF, WORLD_HALF]:
			if side > 0.0 and absf(float(i)) <= 1.0:
				continue  # 南門缺口
			_add_invisible_wall(Vector3(i, 1, side), 2.0, 0.4)
			_add_invisible_wall(Vector3(side, 1, i), 0.4, 2.0)


func _add_invisible_wall(pos: Vector3, size_x: float, size_z: float) -> void:
	var body := StaticBody3D.new()
	body.collision_layer = 1
	body.position = pos
	var col := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(size_x, 3.0, size_z)
	col.shape = shape
	body.add_child(col)
	terrain_root.add_child(body)


func _add_wall_collision(pos: Vector3, rot_y: float, height: float) -> void:
	var body := StaticBody3D.new()
	body.collision_layer = 1
	body.position = pos
	body.rotation.y = rot_y
	var col := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(WALL_W, height, WALL_T + 0.1)
	col.shape = shape
	col.position = Vector3(0, height * 0.5, 0)
	body.add_child(col)
	terrain_root.add_child(body)


func _add_cylinder_collision(pos: Vector3, radius: float, height: float) -> void:
	var body := StaticBody3D.new()
	body.collision_layer = 1
	body.collision_mask = 0
	body.position = pos
	var col := CollisionShape3D.new()
	var shape := CylinderShape3D.new()
	shape.radius = radius
	shape.height = height
	col.shape = shape
	col.position = Vector3(0.0, height * 0.5, 0.0)
	body.add_child(col)
	props_root.add_child(body)


func _build_arena() -> void:
	# 中央圓形鬥技場遺址：半徑 4、16 段半高斷牆（1 公尺高，不擋相機）
	var radius := ARENA_RADIUS
	var segments := 16
	_spawn_points.clear()
	for i in segments:
		var ang := TAU * i / segments
		var pos := Vector3(cos(ang) * radius, 0, sin(ang) * radius)
		var rot := -ang + PI / 2.0
		if i % 8 == 0:
			# 南北城門缺口（放城門模型）；南門是玩家出生方向，只北門留怪物生成點
			_add_model(props_root, WALL_GATE, pos, rot, KS)
			if sin(ang) > 0.0:
				# 北側缺口 → 生成點往場內收 1.5m
				_spawn_points.append(Vector3(cos(ang), 0, sin(ang)) * (radius - 1.5))
			continue
		_add_model(props_root, WALL_HALF, pos, rot, KS)
		_add_wall_collision(pos, rot, WALL_H_FULL * 0.5)
		if i % 4 == 0:
			_add_model(props_root, PILLAR, pos.rotated(Vector3.UP, PI / segments) * 0.96, randf() * TAU, KS * 1.5)
	# 場內只放低矮小碎石
	for i in 5:
		var ang := randf() * TAU
		var d := randf_range(1.2, 3.0)
		_add_model(props_root, RUINS + "rock-small.glb",
			Vector3(cos(ang) * d, 0, sin(ang) * d), randf() * TAU, randf_range(0.5, 0.8))


func _build_outer_ruins() -> void:
	# 外圈（半徑 7~9）：全高牆（2 公尺）、城門與立柱——在活動圈外，
	# 提供圍合感但第三人稱相機高度不會被遮死
	var ring_r := 8.0
	var segments := 20
	for i in segments:
		var ang := TAU * (i + 0.5) / segments
		var pos := Vector3(cos(ang) * ring_r, 0, sin(ang) * ring_r)
		var rot := -ang + PI / 2.0
		var r := randf()
		if i % 5 == 0:
			_add_model(props_root, WALL_GATE, pos, rot, KS)
			var inward := Vector3(cos(ang), 0, sin(ang)) * (ring_r - 1.2)
			if inward.z > -3.0:
				# 避開玩家出生（-z）方向，其餘門可出怪
				_spawn_points.append(inward)
		elif r < 0.4:
			_add_model(props_root, WALL, pos, rot, KS)
			_add_wall_collision(pos, rot, WALL_H_FULL)
		elif r < 0.75:
			_add_model(props_root, WALL_BROKEN, pos, rot, KS)
			_add_wall_collision(pos, rot, WALL_H_FULL)
		else:
			_add_model(props_root, PILLAR, pos, rot, KS * 2.0)
	# 四角柱群
	for corner in [Vector2(-8.0, -8.0), Vector2(8.0, -8.0), Vector2(-8.0, 8.0), Vector2(8.0, 8.0)]:
		for k in 3:
			var p := Vector3(corner.x + randf_range(-0.8, 0.8), 0, corner.y + randf_range(-0.8, 0.8))
			_add_model(props_root, PILLAR, p, randf() * TAU, KS * randf_range(1.4, 2.0))


func _scatter_props() -> void:
	# Kenney fantasy-town：樹約 2.4~3 高、石約 1.2 高 → 原尺寸略縮即可
	var picks: Array[String] = [
		RUINS + "tree.glb", RUINS + "tree-high.glb", RUINS + "tree-crooked.glb",
		RUINS + "rock-large.glb", RUINS + "rock-wide.glb",
	]
	for i in 22:
		var ang := randf() * TAU
		var d := randf_range(6.8, 8.6)
		var pos := Vector3(cos(ang) * d, 0, sin(ang) * d)
		var pick: String = picks[randi() % picks.size()]
		_add_model(props_root, pick, pos, randf() * TAU, randf_range(0.8, 1.3))
		# 樹幹／大石帶一個圓柱碰撞（World 層）：玩家不會穿樹，相機射線也
		# 會避開遮擋（以前樹純裝飾、相機一退就卡進樹冠裡，2026-12-18 修）
		var col_r := 0.34
		var col_h := 2.4
		if pick == RUINS + "rock-large.glb":
			col_r = 0.55
			col_h = 1.2
		elif pick == RUINS + "rock-wide.glb":
			col_r = 0.65
			col_h = 1.0
		_add_cylinder_collision(pos, col_r, col_h)
	# 旗幟與補給箱放競技場內外緣（有辨識度的地標）
	for s in [-1.0, 1.0]:
		_add_model(props_root, PROPS + "banner_red.glb", Vector3(s * 2.6, 0, -ARENA_RADIUS - 0.7), 0.0, 0.55)
		_add_model(props_root, PROPS + "banner_blue.glb", Vector3(s * 2.6, 0, ARENA_RADIUS + 0.7), PI, 0.55)
		_add_model(props_root, EPROPS + "crates_stacked.glb", Vector3(s * 1.5, 0, ARENA_RADIUS + 0.6), randf() * TAU, 0.55)
		_add_model(props_root, EPROPS + "barrel_large.glb", Vector3(s * 2.1, 0, ARENA_RADIUS + 0.5), 0.0, 0.55)
	# 火把立在南城門兩側（玩家出生朝向）
	for s in [-1.0, 1.0]:
		_add_model(props_root, PROPS + "torch_lit.glb", Vector3(s * 0.9, 0, -ARENA_RADIUS - 0.4), 0.0, 1.6)
		var light := OmniLight3D.new()
		light.position = Vector3(s * 0.9, 1.7, -ARENA_RADIUS - 0.4)
		light.light_color = Color(1.0, 0.55, 0.2)
		light.omni_range = 4.0
		light.shadow_enabled = false
		props_root.add_child(light)
	# 南側世界圍牆門口（WorldDirector 在此放城外传送门）：门柱＋火炬地标
	for s in [-1.0, 1.0]:
		_add_model(props_root, PILLAR, Vector3(s * 2.0, 0, WORLD_HALF - 0.3), 0.0, KS * 2.4)
		_add_model(props_root, PROPS + "torch_lit.glb", Vector3(s * 1.4, 0, WORLD_HALF - 0.6), 0.0, 1.6)
