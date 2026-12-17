extends Node3D
## 世界導演（iter-34 世界骨架）：分區載入＋傳送門＋轉場。
##
## 架構：
## - 區域定義讀 resources/regions/*.tres（RegionDef，資料驅動鐵律）。
## - 一次只載入一個區域：built=true 直接實例化其場景（arena=既有
##   World.tscn 不改一行），否則用 Region.tscn（RegionBuilder）程序化生成。
## - 每個相鄰區在門口放傳送門（實模型拱門＋Area3D trigger＋藍色信標光），
##   玩家進入 → 淡出轉場 → 換區 → 落在目標區 spawn_point 內縮處 → 淡入。
## - 區域容器統一命名 "World"：Main 用 get_node_or_null("World/...") 取點，
##   SpawnSystem 用 get_tree().get_first_node_in_group 找節點，命名一致即可。

signal region_entered(region_id: StringName)

const REGIONS_DIR := "res://resources/regions/"
const REGION_SCENE := "res://scenes/world/Region.tscn"
const PORTAL_ARCH := "res://assets/models/environment/walls/wall_doorway.glb"

var current_id: StringName = &""
var _defs := {}                    # id -> RegionDef
var _region_root: Node3D = null    # 目前區域容器（統一命名 "World"）
var _switching := false
var _fade: ColorRect = null

@onready var host: Node3D = $RegionHost


func _ready() -> void:
	_load_defs()
	_build_fade()
	_enter(&"arena")


func _load_defs() -> void:
	_defs.clear()
	var dir := DirAccess.open(REGIONS_DIR)
	if dir == null:
		push_warning("WorldDirector: 找不到 regions 目錄")
		return
	dir.list_dir_begin()
	var f := dir.get_next()
	while f != "":
		if f.ends_with(".tres"):
			var rd := load(REGIONS_DIR + f)
			if rd != null and rd.id != &"":
				_defs[rd.id] = rd
		f = dir.get_next()
	dir.list_dir_end()


func regions() -> Array:
	return _defs.keys()


func def_of(id: StringName) -> Resource:
	return _defs.get(id)


## 進區（非同步：等兩幀讓區域 _ready 拼場完成再放門）。
## free_old=true 時先釋放舊區。呼叫端（_ready / switch_to）都要 await。
func _enter(id: StringName, free_old := true) -> void:
	var def: Resource = _defs.get(id)
	if def == null:
		push_warning("WorldDirector: 未知區域 " + String(id))
		return
	if _region_root != null:
		var old := _region_root
		host.remove_child(old)
		if free_old:
			old.queue_free()
	if def.built:
		var ps: PackedScene = load(String(def.scene_path))
		_region_root = ps.instantiate() as Node3D
	else:
		var rps: PackedScene = load(REGION_SCENE)
		_region_root = rps.instantiate() as Node3D
		_region_root.mode = id
	_region_root.name = "World"
	host.add_child(_region_root)
	current_id = id
	await get_tree().process_frame
	await get_tree().process_frame
	if not is_inside_tree() or _region_root == null or not is_instance_valid(_region_root):
		return
	_place_portals(def)
	region_entered.emit(id)


func _place_portals(def: Resource) -> void:
	# 程序化區：門位置以 RegionBuilder 實際生成的 exit_points 為準；
	# 模組化區（arena）：用 .tres 的 portal_positions。
	# 相鄰清單（target id）一律以 .tres 為準。
	var exits := {}
	if _region_root.has_method("get_exit_points"):
		exits = _region_root.call("get_exit_points")
	var ids: Array = def.neighbor_ids
	var pos: Array = def.portal_positions
	const SENTINEL_X := 9000.0
	for i in ids.size():
		var target: StringName = ids[i]
		var p: Vector3 = pos[i] if pos.size() > i else Vector3(INF, 0, INF)
		if exits.has(target):
			p = exits[target]
		if absf(p.x) > SENTINEL_X:
			continue  # .tres 佔位值＝本區沒有這側的門
		_spawn_portal(target, p)


func _spawn_portal(target: StringName, at: Vector3) -> void:
	var arch := load(PORTAL_ARCH)
	if arch != null:
		var node: Node3D = (arch as PackedScene).instantiate() as Node3D
		node.scale = Vector3.ONE * 1.7
		node.position = at
		# 拱門面向區心（門洞垂直於「門→中心」方向）
		var face := Vector3(at.x, 0, at.z)
		if face.length_squared() > 0.01:
			node.rotation.y = atan2(-face.x, -face.z)
		_region_root.get_node("Props").add_child(node)
	# trigger 區（門洞範圍，只認玩家層）
	var area := Area3D.new()
	area.position = at + Vector3(0, 1.5, 0)
	area.collision_mask = 2  # player 層
	var col := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(3.0, 3.2, 3.0)
	col.shape = shape
	area.add_child(col)
	area.body_entered.connect(_on_portal_enter.bind(target))
	_region_root.add_child(area)
	var beacon := OmniLight3D.new()
	beacon.position = at + Vector3(0, 2.2, 0)
	beacon.light_color = Color(0.5, 0.7, 1.0)
	beacon.omni_range = 4.0
	_region_root.add_child(beacon)


func _on_portal_enter(body: Node3D, target: StringName) -> void:
	if _switching:
		return
	if body == null or not body.is_in_group("player"):
		return
	if not _defs.has(target):
		return
	switch_to(target)


## 帶轉場的換區：淡出 → 換區 → 玩家移到新區落點 → 淡入
func switch_to(target: StringName) -> void:
	if _switching or target == current_id or not _defs.has(target):
		return
	_switching = true
	var tween := create_tween()
	tween.tween_property(_fade, "color:a", 1.0, 0.35)
	await tween.finished
	if not is_inside_tree():
		return
	await _enter(target)
	var player := get_tree().get_first_node_in_group("player")
	if player != null:
		var entry := entry_point_for(target)
		player.global_position = entry
		if player is CharacterBody3D:
			(player as CharacterBody3D).velocity = Vector3.ZERO
		# 進入方向：朝區中心，避免面朝牆
		var to_center := Vector3(-entry.x, 0, -entry.z)
		if to_center.length_squared() > 0.01:
			player.rotation.y = atan2(to_center.x, to_center.z)
	var tween2 := create_tween()
	tween2.tween_property(_fade, "color:a", 0.0, 0.45)
	await tween2.finished
	_switching = false


## 玩家進入 id 區的落點：spawn_point 朝區中心內縮 3m，
## 確保不會直接落在傳送門 trigger 內被立即彈回。
func entry_point_for(id: StringName) -> Vector3:
	var def: Resource = _defs.get(id)
	if def == null:
		return Vector3(0, 0.1, 0)
	var sp: Vector3 = def.spawn_point
	var inward := Vector3(-sp.x, 0, -sp.z)
	if inward.length_squared() > 0.01:
		sp += inward.normalized() * 3.0
	sp.y = 0.1
	return sp


func _build_fade() -> void:
	# 轉場遮罩：CanvasLayer+ColorRect 是 3D 場景最低成本淡入淡出
	var cl := CanvasLayer.new()
	cl.layer = 20
	add_child(cl)
	_fade = ColorRect.new()
	_fade.color = Color(0, 0, 0, 0)
	_fade.set_anchors_preset(Control.PRESET_FULL_RECT)
	_fade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	cl.add_child(_fade)
