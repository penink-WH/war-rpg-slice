extends SceneTree
## nav_reach_probe（iter-34 世界骨架）：驗證 4 區連通與幾何可達。
## ★ 本輪範圍（骨架先行）：不換 Main 的場景結構（SpawnSystem 依賴
##   ../World 的生成點、落怪清理，深度整合列下一輪）。本探針用「影子
##   導演」驗證連通骨架本身：
##  1. resources/regions/*.tres 四區定義齊全
##  2. 相鄰圖雙向對稱、無死鏈（連通性）
##  3. 每個非模組化區用 RegionBuilder 實生成（outskirts/catacomb/
##     highlands）：spawn 與 exit_points 在邊界框內、地標物 ≥ 60、
##     arena 外的門配對正確
##  4. 幾何射線：區內出生點往各門口 raycast 不被實體牆擋死
##  5. 传送门生成路徑：WorldDirector._spawn_portal 實跑（掛進本探針場景）
## headless --script 慣例：逐幀狀態機、不 await 協程；退出擰乾 stream。

const HALF := 36.0
const REGIONS_DIR := "res://resources/regions/"
const REGION_SCENE := "res://scenes/world/Region.tscn"

var _frames := 0
var _phase := 0
var _failures: Array[String] = []
var _defs := {}
var _queue: Array = []
var _host: Node3D = null
var _pending_region: Node = null


func _initialize() -> void:
	_host = Node3D.new()
	root.add_child(_host)
	# 玩家 proxy（layer 2，給 raycast 排除與 portal 判定用）
	var body := CharacterBody3D.new()
	body.collision_layer = 2
	body.collision_mask = 1
	body.add_to_group("player")
	var col := CollisionShape3D.new()
	var shape := CapsuleShape3D.new()
	col.shape = shape
	body.add_child(col)
	_host.add_child(body)
	_load_defs()


func _load_defs() -> void:
	_defs.clear()
	var dir := DirAccess.open(REGIONS_DIR)
	if dir == null:
		_fail("找不到 regions 目錄")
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


func _fail(msg: String) -> void:
	_failures.append(msg)
	push_warning("NAVREACH FAIL: " + msg)


func _process(_delta: float) -> bool:
	_frames += 1
	match _phase:
		0:
			if _frames < 5:
				return false
			_check_graph()
			_queue = [&"outskirts", &"catacomb", &"highlands"]
			_phase = 1
			return false
		1:
			# 逐區實生成：add 後等 10 幀讓 RegionBuilder._ready 拼場。
			# ★ 先掛腳本再進樹：--script 模式 class_name 不在全域命名空間
			#   （SpawnSystem 同坑），.tscn 節點型別 parse 成 Node3D，
			#   直接 .mode 會噴 Invalid assignment。set_script 後 duck 設定。
			if _queue.is_empty():
				return _finish()
			var ps: PackedScene = load(REGION_SCENE)
			_pending_region = ps.instantiate() as Node3D
			_pending_region.set_script(load("res://scripts/world/RegionBuilder.gd"))
			_pending_region.set("mode", _queue[0])
			_host.add_child(_pending_region)
			_frames = 0
			_phase = 2
			return false
		2:
			if _frames < 12:
				return false
			_check_region(_queue[0])
			# ★ 必須 free()：--script 模式 queue_free 要等場景树清理，
			#   下一區 instantiate 前舊區還在 → get_children 抓到舊區域的
			#   Area3D，判定全錯（實測踩坑）
			_host.remove_child(_pending_region)
			_pending_region.free()
			_pending_region = null
			_queue.pop_front()
			_frames = 0
			_phase = 1
			return false
	return _finish()


func _check_graph() -> void:
	if _defs.size() < 4:
		_fail("區域定義不足 4（=%d）" % _defs.size())
		return
	for want in [&"arena", &"outskirts", &"catacomb", &"highlands"]:
		if not _defs.has(want):
			_fail("缺少區域定義 " + String(want))
	for id in _defs:
		var def: Resource = _defs[id]
		var nbs: Array = def.neighbor_ids
		if nbs.is_empty():
			_fail("區 %s 無相鄰區" % String(id))
		for nb in nbs:
			if not _defs.has(nb):
				_fail("區 %s 指向未知區 %s" % [String(id), String(nb)])
				continue
			var back: Array = (_defs[nb] as Resource).neighbor_ids
			if not back.has(id):
				_fail("連通單向：%s → %s 無回程" % [String(id), String(nb)])


func _check_region(id: StringName) -> void:
	var rg := _pending_region
	if rg == null:
		_fail("區 %s 生成失敗" % String(id))
		return
	# 先把玩家移到本區出生點（raycast 起點用世界座標）
	var player := get_first_node_in_group("player")
	var exits: Dictionary = rg.call("get_exit_points")
	var spawn: Vector3 = rg.call("get_spawn_point")
	if player != null:
		(player as Node3D).global_position = spawn
	var def: Resource = _defs[id]
	if absf(spawn.x) > HALF + 1.0 or absf(spawn.z) > HALF + 1.0:
		_fail("區 %s spawn 出界 %s" % [String(id), str(spawn)])
	var nbs: Array = def.neighbor_ids
	for nb in nbs:
		if not exits.has(nb):
			_fail("區 %s 缺出口 %s" % [String(id), String(nb)])
			continue
		var p: Vector3 = exits[nb]
		if absf(p.x) > HALF + 1.5 or absf(p.z) > HALF + 1.5:
			_fail("區 %s 出口 %s 出界 %s" % [String(id), String(nb), str(p)])
		# 出生點→門口不被實體牆擋（命中距離應接近門口距離）
		var to := p - spawn
		to.y = 0
		var dist := to.length()
		if dist > 1.0:
			var space := root.get_world_3d().direct_space_state
			var from := spawn + Vector3(0, 1.0, 0)
			var q := PhysicsRayQueryParameters3D.create(
				from, from + to.normalized() * (dist + 2.0), 1)
			var hit := space.intersect_ray(q)
			if not hit.is_empty():
				var hd: float = from.distance_to(hit.position)
				if hd < dist - 3.0:
					_fail("區 %s 出生點往 %s 被擋於 %.1fm（門口 %.1fm）"
						% [String(id), String(nb), hd, dist])
	# 地標/物件量（MISSION：地圖要豐富）
	var pc := int(rg.get("prop_count"))
	if pc < 60:
		_fail("區 %s 物件數 %d < 60" % [String(id), pc])
	# 地形碰撞量（可行走面積的代理指標）
	var bodies := 0
	for c in rg.get_node("Terrain").get_children():
		if c is StaticBody3D:
			bodies += 1
	if bodies < 2:
		_fail("區 %s 地形碰撞體不足（=%d）" % [String(id), bodies])
	# 傳送門生成路徑實跑（WorldDirector 的 _spawn_portal：拱門+trigger+信標）。
	# 掛腳本但不進樹的 director（_ready 只對進樹節點觸發，不會跑），
	# 塞入 _region_root 引用後直接呼叫私有方法。
	var director_script := load("res://scripts/world/WorldDirector.gd")
	var dir_node := Node3D.new()
	dir_node.set_script(director_script)
	dir_node.set("_region_root", rg)
	dir_node.call("_spawn_portal", &"arena", exits.values()[0] as Vector3)
	var found := false
	for c in rg.get_children():
		if c is Area3D:
			found = true
	if not found:
		_fail("區 %s _spawn_portal 未產生 trigger Area" % String(id))
	dir_node.free()


func _finish() -> bool:
	if _failures.is_empty():
		print("NAVREACH PASS")
	else:
		print("NAVREACH FAILED: %d 項" % _failures.size())
	_clear_all_streams(root)
	quit(0 if _failures.is_empty() else 1)
	return true


func _clear_all_streams(node: Node) -> void:
	for c in node.get_children():
		_clear_all_streams(c)
	if node is AudioStreamPlayer or node is AudioStreamPlayer3D:
		(node as AudioStreamPlayer).stop()
		(node as AudioStreamPlayer).stream = null

