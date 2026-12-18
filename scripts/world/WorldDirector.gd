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
const NPCS_DIR := "res://resources/npcs/"
const REGION_SCENE := "res://scenes/world/Region.tscn"
const NPC_SCENE := "res://scenes/world/Npc.tscn"
const PORTAL_ARCH := "res://assets/models/environment/walls/wall_doorway.glb"

var current_id: StringName = &""
var _defs := {}                    # id -> RegionDef
var _npcs := {}                    # npc id -> NpcDef（全區掃描，進區按 region 篩）
var _region_root: Node3D = null    # 目前區域容器（統一命名 "World"）
var _switching := false
var _fade: ColorRect = null
## 敵人／聖物場景注入（iter-35 多區佈防）：Main 在載入後 call
## set_enemy_scenes() 灌入；區域場景不反向引用角色場景（分層鐵律）
var _enemy_scenes := {}            # "warrior"/"mage" -> PackedScene
var _relic_scene: PackedScene = null

@onready var host: Node3D = $RegionHost


func _ready() -> void:
	_load_defs()
	_load_npcs()
	_build_fade()
	add_to_group("world_director")
	_ensure_dialogue()
	_enter(&"arena")


## 調試/截圖輔助：把整個區域樹搬到世界座標 p（区域根原點平移）。
## 導航、碰撞、傳送門都是子節點，跟著走——用於截圖模式把「遠區」借位
## 到原點拍大景（不觸發傳送門、不改帳務）。正式局不呼叫。
func debug_shift_region(p: Vector3) -> void:
	if _region_root != null and is_instance_valid(_region_root):
		_region_root.global_position = p


## 對話系統跨區單例（iter-36）：掛本節點而非區域容器——切區重建玩家/區域時
## 對話 UI 不中斷；對話中由 DialogueSystem 直接鎖玩家移動輸入
func _ensure_dialogue() -> void:
	if get_node_or_null("DialogueSystem") == null:
		var ds := preload("res://scenes/ui/Dialogue.tscn").instantiate()
		ds.name = "DialogueSystem"
		add_child(ds)


func _load_defs() -> void:
	_defs.clear()
	var dir := DirAccess.open(REGIONS_DIR)
	if dir == null:
		push_warning("WorldDirector: 找不到 regions 目錄")
		return
	dir.list_dir_begin()
	var f := dir.get_next()
	while f != "":
		# ★ 匯出後 PCK 目錄列出的是 Arena.tres.remap（不是 .tres）：直接比
		# 副檔名會把全部區域跳過 → WorldDirector 找不到 arena、場上只剩灰色
		# 虛空與黑剪影玩家（2026-12-18 實機踩雷）。先剝 .remap 再判斷。
		var base := f.trim_suffix(".remap")
		if base.ends_with(".tres"):
			var rd := load(REGIONS_DIR + base)
			if rd != null and rd.id != &"":
				_defs[rd.id] = rd
		f = dir.get_next()
	dir.list_dir_end()


## NPC 定義掃描（iter-36，NpcDef 以 region 欄位自報家門，區不持名冊）
func _load_npcs() -> void:
	_npcs.clear()
	var dir := DirAccess.open(NPCS_DIR)
	if dir == null:
		return
	dir.list_dir_begin()
	var f := dir.get_next()
	while f != "":
		# ★ 同 _load_defs：匯出後是 Npc.tres.remap
		var base := f.trim_suffix(".remap")
		if base.ends_with(".tres"):
			var nd := load(NPCS_DIR + base)
			if nd != null and nd.id != &"" and _defs.has(nd.region):
				_npcs[nd.id] = nd
		f = dir.get_next()
	dir.list_dir_end()


func regions() -> Array:
	return _defs.keys()


## Main 注入敵人／聖物場景（在 change_scene 之後 call_deferred 呼叫，
## 可能晚於首次 _enter——那时已進區的区不補注入，由下次進區生效；
## arena 是 built 區不吃注入，無影響）
func set_enemy_scenes(scenes: Dictionary, relic: PackedScene) -> void:
	_enemy_scenes = scenes
	_relic_scene = relic


func def_of(id: StringName) -> Resource:
	return _defs.get(id)


## 本局決戰區（BOSS 鎮守區）。iter-35 契約：BOSS 只在 arena，
## SpawnSystem 用本常數而非 current_id 判定（玩家讀檔落點會改 current_id，
## 不影響 BOSS 歸屬）
func boss_region() -> StringName:
	return &"arena"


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
	# ★ current_id 在進樹「之前」點火（iter-35）：区域 _ready 拼場期間
	# SpawnSystem 逐幀追隨 _world，若等 add_child 後才設，拼場與生成排程
	# 之間會有一幀 _world=null 空洞；且 switch_to_start 的同步段讀不到區 id。
	current_id = id
	host.add_child(_region_root)
	await get_tree().process_frame
	await get_tree().process_frame
	if not is_inside_tree() or _region_root == null or not is_instance_valid(_region_root):
		return
	_place_portals(def)
	_inject_ambush(def)
	_place_npcs()
	region_entered.emit(id)


## 本區 NPC 進場（iter-36，掛區域容器：切區連容器 free，天然零跨區殘留）。
## 站位解析 anchor："spawn"＝出生點旁；"exit:<區id>"＝該門口內縮 4m 面向門口；
## 錨點查不到退回 .tres 的 pos。--script 測試模式下 Npc.tscn 载入照樣可用
## （preload 常量路徑，非 class_name 解析，舊坑不觸發）。
func _place_npcs() -> void:
	if _region_root == null or _npcs.is_empty():
		return
	var has_exits := _region_root.has_method("get_exit_points")
	var spawn_v: Vector3 = (
		_region_root.get_spawn_point() if has_exits else Vector3.ZERO)
	var npc_root := Node3D.new()
	npc_root.name = "Npcs"
	_region_root.add_child(npc_root)
	var npc_ps: PackedScene = load(NPC_SCENE)
	for nid in _npcs:
		var nd: Resource = _npcs[nid]
		if nd.region != current_id:
			continue
		# 解鎖制名冊（iter-37）：NpcRegistry 鎖定的 NPC 暫不進場
		# （任務完成解鎖後，下次進區生效）
		var reg := get_node_or_null("/root/NpcRegistry")
		if reg != null and not bool(reg.call("is_unlocked", String(nid))):
			continue
		var at: Vector3 = nd.pos
		var face: float = nd.facing
		var anchor := String(nd.anchor)
		if anchor == "spawn" and has_exits:
			at = spawn_v + Vector3(3.0, 0, 3.0)
			face = PI * 0.75
		elif anchor.begins_with("exit:") and has_exits:
			var exits: Dictionary = _region_root.call("get_exit_points")
			var door: Vector3 = exits.get(StringName(anchor.substr(5)), Vector3(INF, 0, INF))
			if absf(door.x) < 9000.0:
				var inward := (spawn_v - door).normalized()
				at = door + inward * 4.0
				face = atan2(inward.x, inward.z) + PI
		var inst := npc_ps.instantiate()
		inst.call("setup", nd, at, face)
		npc_root.add_child(inst)


## 把 .tres 佈防設定＋注入的場景交給區域生成器（RegionBuilder 下一幀生成）。
## built 區（arena）自己沒有佈防機制——arena 由 SpawnSystem 直接生成，跳過。
func _inject_ambush(def: Resource) -> void:
	if def.built:
		return
	if _region_root.has_method("apply_enemy_config"):
		var counts_v: Variant = def.get("enemy_counts")
		var counts: Dictionary = counts_v if typeof(counts_v) == TYPE_DICTIONARY else {}
		var relics_v: Variant = def.get("relic_count")
		var n_relics: int = int(relics_v) if relics_v != null else 0
		_region_root.call("apply_enemy_config", counts, _enemy_scenes, n_relics, _relic_scene)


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
		# 拱門朝向用區本地座標（exit_points/spawn 都是區內局部系）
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
	# ★ 切區清帳（iter-35 實測踩坑 total=20 alive=16）：換區 free 舊區容器時，
	# 場上怪的 Die 狀態 exit 回呼同幀送達死亡帳——舊局的 alive 扣帳、區外殲滅
	# 帳全變成殭屍帳。切區前把「場上帳」清掉：alive 語意＝目前區壓力，進新區
	# 由该区帳重建（區外怪走靜態帳，不受切區影響）
	GameManager.monsters_alive = 0
	GameManager.monsters_alive_died = 0
	# ★ 推世代（iter-35 踩坑 save_test 讀檔局 alive=16）：上面清的只是
	# 計數，free 舊區觸發的 exit 死亡帳在同幀之後仍會送達。推世代讓這些
	# 帳全部過期——on_monster_died / take_offregion_kill 的章閘直接忽略
	GameManager.bump_register_epoch()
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
	_place_player_at_entry()
	var tween2 := create_tween()
	tween2.tween_property(_fade, "color:a", 0.0, 0.45)
	await tween2.finished
	_switching = false


## 讀檔落區（iter-35）：Main 在 _ready 同步段呼叫，此時場景剛進樹、
## _enter("arena") 的區域還未執行 _ready（_region_root 尚未進物理空間），
## 直接同步換區、不淡入淡出（讀檔本來就是黑畫面进场）。
## 玩家位置在後續幀由 _process 哨兵補放一次（見 _readland_pending）——
## Main._ready 執行時玩家可能還沒完成 _ready，global_position 會被
## CharacterBody3D 的物理同步覆蓋（實測慣例：位置要在進樹穩定後落地）。
var _readland_pending: StringName = &""


func switch_to_start(target: StringName) -> void:
	if not _defs.has(target) or target == current_id:
		return
	_switching = true
	await _enter(target)
	_switching = false
	_readland_pending = target


func _process(_delta: float) -> void:
	if _readland_pending == &"":
		return
	# 等玩家進樹且本節點仍在樹（換場作廢）後落位，一次完成
	var player := get_tree().get_first_node_in_group("player") as Node3D
	if player == null or not is_inside_tree():
		return
	_readland_pending = &""
	_place_player_at_entry()


## 把玩家放到目前區域的入口落點（換區／讀檔共用）
func _place_player_at_entry() -> void:
	var player := get_tree().get_first_node_in_group("player") as Node3D
	if player == null:
		return
	var entry := entry_point_for(current_id)
	player.global_position = entry
	if player is CharacterBody3D:
		(player as CharacterBody3D).velocity = Vector3.ZERO
	# 進入方向：朝區中心，避免面朝牆
	var to_center := Vector3(-entry.x, 0, -entry.z)
	if to_center.length_squared() > 0.01:
		player.rotation.y = atan2(to_center.x, to_center.z)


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
