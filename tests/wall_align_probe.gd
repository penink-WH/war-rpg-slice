extends SceneTree
## wall_align_probe（iter-38c）：驗證區域牆列與碰撞盒方向正確（使用者回報
## 「入場門那一面與對面牆轉了 90°」的回歸測試）。
## 契約（RegionBuilder._wall_run）：
##  - 模型 yaw = atan2(-dir.z, dir.x)：沿 X 的牆 rot≈0、沿 Z 的牆 rot≈∓PI/2
##  - 每個帶碰撞的牆段，本體 rotation.y 與碰撞盒 rotation.y 相同
##  - 碰撞盒局部長邊沿 X（Vector3(4s, 2s, 0.5)），world 長軸 = 牆方向
##  - 城門模型（wall_doorway）跨牆軸 = 跨其 yaw 的局部 X，且通過門口射線不被擋
## headless --script 慣例：逐幀狀態機、不 await；Region 先掛腳本再進樹。

const REGION_SCENE := "res://scenes/world/Region.tscn"
const TOL := 0.02
## 負向自測開關：非 0 → 把 outskirts 所有牆本體 yaw 注入「舊 bug 值」
## （Vector2(dir.x, dir.y).angle()+PI/2，X 向牆 = +PI/2），探針必須 FAIL。
## 證明本測試抓得到這次的使用者回報（手動跑用，run_tests 保持 0）
var _inject_bad := 0.0

var _frames := 0
var _phase := 0
var _failures: Array[String] = []
var _queue: Array = [&"outskirts", &"catacomb", &"highlands"]
var _host: Node3D = null
var _pending: Node = null


func _initialize() -> void:
	# 負向自測旗標手動解析（run_tests 不帶 → 正常正向驗證）
	if "--inject-bad" in OS.get_cmdline_user_args():
		_inject_bad = 1.0
	_host = Node3D.new()
	root.add_child(_host)
	# 玩家 proxy（layer 2，門口射線排除用）
	var body := CharacterBody3D.new()
	body.collision_layer = 2
	body.collision_mask = 1
	body.add_to_group("player")
	var col := CollisionShape3D.new()
	col.shape = CapsuleShape3D.new()
	body.add_child(col)
	_host.add_child(body)


func _fail(msg: String) -> void:
	_failures.append(msg)
	push_warning("WALLALIGN FAIL: " + msg)


func _process(_delta: float) -> bool:
	_frames += 1
	match _phase:
		0:
			if _frames < 3:
				return false
			_phase = 1
			return false
		1:
			if _queue.is_empty():
				return _finish()
			var ps: PackedScene = load(REGION_SCENE)
			_pending = ps.instantiate() as Node3D
			_pending.set_script(load("res://scripts/world/RegionBuilder.gd"))
			_pending.set("mode", _queue[0])
			_host.add_child(_pending)
			_frames = 0
			_phase = 2
			return false
		2:
			if _frames < 12:
				return false
			if _inject_bad > 0.0 and StringName(String(_queue[0])) == &"outskirts":
				# 負向自測：把沿 X 牆列本體 yaw 改成舊 bug 值（+PI/2），
				# 盒不動——舊 bug 的準確指紋，探針必須抓出來
				var props0: Node3D = _pending.get_node("Props")
				var terrain0: Node3D = _pending.get_node("Terrain")
				for c in terrain0.get_children():
					var b := c as StaticBody3D
					if b != null and absf(b.rotation.y) < TOL \
							and absf(b.position.x) > 20.0 and absf(absf(b.position.z) - 35.0) < 0.5:
						var mm := _model_at(props0, b.position, b.rotation.y)
						if mm != null:
							mm.rotation.y = PI / 2.0
			_check_region(_queue[0])
			# ★ free()（非 queue_free）：--script 模式舊區不清會互抓（nav 同坑）
			_host.remove_child(_pending)
			_pending.free()
			_pending = null
			_queue.pop_front()
			_frames = 0
			_phase = 1
			return false
	return _finish()


## 兩角度是否同向（mod PI）
func _same_axis(a: float, b: float) -> bool:
	var d := fmod(absf(a - b), PI)
	return minf(d, PI - d) < TOL


## 從模型父節點（Props）找「水平位置 ≈ at 的 XZ」的牆段本體。
## ★ 高度不可比對：碰撞盒 y=1.0*scale、模型 y=0（_wall_run 本來就不同高）
func _model_at(props: Node, at: Vector3, rot: float) -> Node3D:
	for c in props.get_children():
		var n := c as Node3D
		if n == null:
			continue
		if Vector2(n.position.x, n.position.z).distance_to(Vector2(at.x, at.z)) < 0.1 \
				and _same_axis(n.rotation.y, rot):
			return n
	return null


## 找 body.position ≈ at 的 StaticBody3D
func _body_at(terrain: Node, at: Vector3) -> StaticBody3D:
	for c in terrain.get_children():
		var b := c as StaticBody3D
		if b != null and b.position.distance_to(at) < 0.1:
			return b
	return null


## 取碰撞體的局部 BoxShape 尺寸
func _box_size(body: StaticBody3D) -> Vector3:
	for c in body.get_children():
		var cs := c as CollisionShape3D
		if cs != null and cs.shape is BoxShape3D:
			return (cs.shape as BoxShape3D).size
	return Vector3.ZERO


func _check_region(id: StringName) -> void:
	var rg := _pending
	if rg == null:
		_fail("區 %s 生成失敗" % String(id))
		return
	var terrain: Node3D = rg.get_node("Terrain")
	var props: Node3D = rg.get_node("Props")
	var checked := 0
	var gate_checked := 0
	# 先收集本區所有牆碰撞盒（本體高 2*scale ≤ 4，排除無形邊界牆 h=2@y=2 與
	# 柱/台等方形盒：只認局部「長邊 ≥ 3×短邊」的細長盒）
	var wall_boxes: Array[StaticBody3D] = []
	for c in terrain.get_children():
		var body := c as StaticBody3D
		if body == null:
			continue
		var size := _box_size(body)
		var long_side := maxf(size.x, size.z)
		var short_side := minf(size.x, size.z)
		# ★ 只認 _wall_run 的牆盒（高 = 2*scale，scale ∈ {0.6,1.0,1.6} →
		#   y ∈ [0.8, 3.2]）：無形邊界牆 y=2.0 但厚 0.6 非細長、柱盒方形、
		#   台階盒巨大，都不入列
		if size.y < 0.7 or size.y > 3.3:
			continue
		if size.x <= 0.0 or short_side <= 0.0 or long_side < 2.5 or long_side < short_side * 3.0:
			continue
		wall_boxes.append(body)
	for body in wall_boxes:
		var size2: Vector3 = _box_size(body)
		var rot := body.rotation.y
		# 1) 模型本體與碰撞盒同 yaw、同位置
		var model := _model_at(props, body.position, rot)
		if model == null:
			_fail("區 %s 牆盒 (%s) 找不到同位同角度的牆模型" % [String(id), str(body.position)])
			continue
		# 2) 牆列都沿軸（X 或 Z），rot 應 ≈ 0 或 ≈ ±PI/2（mod PI）
		var rmod := fmod(absf(rot), PI)
		if minf(rmod, absf(rmod - PI)) > TOL and absf(rmod - PI / 2.0) > TOL:
			_fail("區 %s 牆 rot=%.3f 非軸對齊" % [String(id), rot])
		# 3) 盒局部長邊恆沿 X（_wall_run 給 Vector3(4s, 2s, .5)），經 body
		#    旋轉後 world 長軸必須落在牆列方向：rot≈0（沿 X 牆）→ world 長
		#    軸沿 X；rot≈±PI/2（沿 Z 牆）→ world 長軸沿 Z。
		#    舊 bug 的指紋：模型轉了 90° 而盒沒轉（world 長軸垂直牆列）。
		var axis := Vector3(size2.x * cos(rot), 0.0, -size2.x * sin(rot))
		if absf(rmod) < TOL or absf(rmod - PI) < TOL:
			if absf(axis.x) < absf(axis.z):
				_fail("區 %s rot≈0（沿X牆）但盒 world 長軸偏 Z" % String(id))
		elif absf(rmod - PI / 2.0) < TOL:
			if absf(axis.z) < absf(axis.x):
				_fail("區 %s rot≈PI/2（沿Z牆）但盒 world 長軸偏 X" % String(id))
		checked += 1
	if checked < 20:
		_fail("區 %s 可驗證牆段太少（=%d）" % [String(id), checked])
	# 4) 城門模型（wall_doorway）跨軸正確：在 exit_points 找 rot 為
	#    0（跨 X，南北牆）或 PI/2（跨 Z，東西牆）的牆門模型。
	#    ★ 驗法＝盒幾何而非穿門射線：穿門路徑必經「模型本身無碰撞的
	#    門洞」與「區邊界無形牆的門缺口」，射線測試測的是環境不是朝向
	#    （實測 4.7m 命中＝邊界無形牆本體，從門內發射一定先撞上它）。
	#    正確指紋：門的 wall 部分（碰撞盒局部 ±2,±0.5）在 rot 下，world
	#    長軸 ∥ 牆列方向（沿牆、讓出通道）；rot 錯 90° 時長軸會橫過通道。
	var exits: Dictionary = rg.call("get_exit_points")
	for exv in exits.values():
		var ex: Vector3 = exv
		# 區中心→門方向 = 牆列跨軸（南北牆在 ±z、跨 X）。門的 wall 部分
		# world 長軸必須垂直於它（＝沿牆）。
		var out := Vector3(ex.x, 0, ex.z).normalized()
		for gr in props.get_children():
			var g := gr as Node3D
			if g == null or g.position.distance_to(ex) > 0.3:
				continue
			var gyaw := fmod(absf(g.rotation.y), PI)
			if not (gyaw < TOL or absf(gyaw - PI) < TOL or absf(gyaw - PI / 2.0) < TOL):
				continue
			gate_checked += 1
			# 門本體（glb 根）無碰撞體（實測）→ 幾何驗證：掃子樹所有
			# MeshInstance3D，用 aabb 變換到 world 求合併 AABB。rot 錯 90°
			# 時本體長軸會橫過通道（沿牆軸與跨牆軸互換）。
			var ab := _node_world_aabb(g)
			if ab.size == Vector3.ZERO:
				continue
			if absf(ab.size.x) < ab.size.z and absf(out.z) > absf(out.x):
				_fail("區 %s 門口 %s rot≈0 但本體長軸沿 Z（橫過通道）" % [String(id), str(ex)])
			if absf(ab.size.z) < ab.size.x and absf(out.x) > absf(out.z):
				_fail("區 %s 門口 %s rot≈PI/2 但本體長軸沿 X（橫過通道）" % [String(id), str(ex)])
			# 且門的方向要與相鄰牆列一致：門口 6m 內如有牆盒，
			# 必有一個同 rot（mod PI）的牆段
			var wall_rot_ok := false
			var any_nearby := false
			for body in wall_boxes:
				if Vector2(body.position.x, body.position.z).distance_to(
						Vector2(ex.x, ex.z)) < 6.0:
					any_nearby = true
					if _same_axis(body.rotation.y, g.rotation.y):
						wall_rot_ok = true
						break
			if any_nearby and not wall_rot_ok:
				_fail("區 %s 門口 %s 與相鄰牆列 rot 不一致" % [String(id), str(ex)])
	if gate_checked == 0:
		_fail("區 %s 找不到可驗的城門模型" % String(id))


## 節點子樹所有 MeshInstance3D 的 world AABB 合併（無网格時回 ZERO）
func _node_world_aabb(n: Node3D) -> AABB:
	var out_ab := AABB()
	var found := false
	var stack: Array[Node] = [n]
	while not stack.is_empty():
		var c: Node = stack.pop_back()
		var mi := c as MeshInstance3D
		if mi != null and mi.mesh != null:
			var wab := mi.global_transform * mi.get_aabb()
			out_ab = wab if not found else out_ab.merge(wab)
			found = true
		for k in c.get_children():
			stack.append(k)
	return out_ab


func _finish() -> bool:
	if _failures.is_empty():
		print("WALLALIGN PASS")
	else:
		print("WALLALIGN FAILED: %d 項" % _failures.size())
	_clear_all_streams(root)
	quit(0 if _failures.is_empty() else 1)
	return true


func _clear_all_streams(node: Node) -> void:
	for c in node.get_children():
		_clear_all_streams(c)
	if node is AudioStreamPlayer or node is AudioStreamPlayer3D:
		(node as AudioStreamPlayer).stop()
		(node as AudioStreamPlayer).stream = null
