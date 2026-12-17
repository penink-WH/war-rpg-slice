extends Node
## 玩家動作殘影（after-image）：閃避翻滚期間，每隔一小段時間把玩家「當前
## 姿勢」複製成半透明金色殼留在原地，快速淡出——高速位移不再「滑過去」，
## 有速度感與重量感（iter-23 動作回饋打磨，視覺審查回饋第 2 點）。
##
## ★ 4.8 gl_compatibility 實測死路（都試過，勿再走）：
##  · next_pass ShaderMaterial 掛 glb 骨架網格的 material_override：零像素
##  · MeshInstance3D.get_skinned_mesh()：4.8 已移除，不存在
##  · 裸 MeshInstance3D + 原 skin 掛場景層：無骨架可读 → 渲染殘缺破圖
## → 正解：殼 = 再實例一份同一個 glb PackedScene（自带骨架+AnimationPlayer），
##   骨架姿勢從玩家骨架逐骨拷貝、自己的 AnimationPlayer 不 play 即凍結，
##   逐網格蓋金色 unshaded 材質。實測姿勢還原正確。
##
## 逐殼獨立材質實例：殼寿命錯峰，共用一張會全部同步淡（實測拖尾變一閃一閃）。
##
## ★ 時間基準用真實秒（Time.get_ticks_usec）：LIFE 0.32s 太短，卡頓時一幀
## 就能把 delta 扣光，殼「生了但 0 次被看到」（實測踩坑）。
##
## 掛 autoload：玩家可能由 SpawnSystem 執行期生成（node_added 認領），也可
## 能是 Main.tscn 的靜態節點（autoload _ready 早於場景進樹，node_added 來
## 不及）→ _ready 補一次延遲掃描兜底；閃避 start/stop 呼叫 start()/stop()。

## 殘影殼間隔（秒）：0.6s 翻滚 ≈ 4 影
const FRAME_INTERVAL := 0.14
## 殼存活時間（秒）
const LIFE_SEC := 0.32
## 殼起始金色（淡出＝往暗金插值，見 _tick_shells）
const BASE_COLOR := Color(1.0, 0.78, 0.35)
const MSEC := 1000000.0
## 殼最多同屏數。★ 成本實測：殼＝glb 實例（15 網格＋41 骨骨架），
## gl_compatibility 下每幀骨架蒙皮很貴，5 殼讓翻滚幀 450ms——
## 拖尾要的是「剛剛經過」的錯覺，3 殼（≈0.28s 窗口）視覺足夠
const MAX_SHELLS := 3

var _enabled := false
var _elapsed := 0.0
var _player: Node3D = null
var _model_root: Node3D = null
# Array[{node, mats, born}]：殼 + 它的逐殼材質列表 + 出生時刻（µs）
var _shells: Array[Dictionary] = []
var _last_usec := 0
var _shell_scene: PackedScene = null


func _ready() -> void:
	get_tree().node_added.connect(_on_node_added)
	# ★ 4.8 實測雷：autoload 本體的 _ready 在 scene 載入「之前」跑，
	# Main.tscn 裡靜態的 Player 進樹時 node_added 訊號根本還沒接上——
	# 只靠 node_added 會漏認第一批玩家。補一次延遲掃描兜底。
	_scan.call_deferred()


func _scan() -> void:
	for n in get_tree().get_nodes_in_group("player"):
		if n is Node3D and n.get("stats") != null:
			attach(n as Node3D)
			return


func _on_node_added(n: Node) -> void:
	# 玩家可能換局重生（重開場景）：新 player 進樹就重新認領。
	# ★ 4.8 實測雷：node_added 在 add_child 瞬間派發，此時 CharacterBase/
	# PlayerController 的 _ready 還沒跑、群組歸屬尚未建立（is_in_group 恒
	# false）。正確判據＝認場景檔節點名 "Player"（同 roar boss 攔截慣例）
	if String(n.name) == "Player" and n is Node3D and n.get("stats") != null:
		attach(n as Node3D)


func attach(player: Node3D) -> void:
	# 玩家換認（含 --script 局補掛的第二次 attach）：殘影計時與殼全部
	# 作廢——計時不歸零會讓新玩家進樹當幀生殼；不清殼的話，舊殼的
	# 世界隨舊場景 free 後，is_instance_valid 仍真（強參考殭屍）、
	# 但 global transform 髒，讀 position 刷 "!is_inside_tree"（實測）。
	if player != _player:
		_elapsed = 0.0
		_enabled = false
		for rec in _shells:
			var sh := rec.node as Node
			if is_instance_valid(sh):
				sh.queue_free()
		_shells.clear()
	_player = player
	_model_root = player.get_node_or_null("ModelRoot") as Node3D


func start() -> void:
	if _player == null or _model_root == null:
		return
	_enabled = true
	_last_usec = Time.get_ticks_usec()
	# 立刻生第一影（enter 當幀就有東西），其後每 FRAME_INTERVAL 一影
	_elapsed = FRAME_INTERVAL


func stop() -> void:
	_enabled = false


func clear() -> void:
	_enabled = false
	for rec in _shells:
		var sh := rec.node as Node
		if is_instance_valid(sh):
			sh.queue_free()
	_shells.clear()


func _process(_delta: float) -> void:
	# ★ attach 是在 node_added 瞬間認領的——此刻玩家 ModelRoot 還沒進樹，
	#   對它讀 global_position 會刷 "!is_inside_tree" 錯誤（--script 局
	#   dash 段實測）。未進樹一律不生殼。
	if _enabled and (_model_root == null or not _model_root.is_inside_tree()):
		_enabled = false
	var now := Time.get_ticks_usec()
	if _enabled:
		_elapsed += _delta_real(now)
		if _elapsed >= FRAME_INTERVAL:
			_elapsed = 0.0
			_spawn_shell(now)
	_last_usec = now
	_tick_shells(now)


func _delta_real(now: int) -> float:
	var d := float(now - _last_usec) / MSEC
	# 換場/暫停造成的巨大跳動不計（防一次扣光計時）
	return clampf(d, 0.0, 0.25)


func _tick_shells(now: int) -> void:
	# ★ 4.8 headless 實測死結：_shells 的 rec.node 是強參考，queue_free 的殼
	# 要等到引擎於幀尾真正 free 後才失效；若用 `while not _shells.is_empty()`
	# 搭配「只在過期/失效時 pop_front」的寫法，當殼仍存活且未過期時，上面的
	# continue 永不執行 → 同隊首重複處理 → 無限迴圈整個進程卡死。
	# 正解：for + break，讓每幀最多只處理「一個」殼。視覺上殼間隔 0.14s、
	# 存活 0.32s → 最多 3 殼，逐幀輪播 3 次就處理完。
	for i in range(_shells.size() - 1, -1, -1):
		var rec: Dictionary = _shells[i]
		var sh := rec.node as Node3D
		var t := float(now - int(rec.born)) / MSEC
		if t >= LIFE_SEC or not is_instance_valid(sh):
			_shells.remove_at(i)
			if is_instance_valid(sh):
				sh.queue_free()
			continue
		# 殼往暗金插值＝在深色戰場上「淡出」（實心 MIX，不用 alpha：
		# ALPHA_SCISSOR 在 gl_compatibility 會把殼渲染成撕裂色塊，實測）
		var k := t / LIFE_SEC
		var c := Color(1.0, 0.78, 0.35).lerp(Color(0.45, 0.3, 0.1), k)
		for mo in rec.mats:
			(mo as StandardMaterial3D).albedo_color = c
			(mo as StandardMaterial3D).emission_energy_multiplier = 0.6 * (1.0 - k)
		sh.position += Vector3(0, 0.3 * t * 0.05, 0)
		# 只處理一個就中斷：避免「隊首已處理但尚未到期」時卡死
		break


func _spawn_shell(now: int) -> void:
	# ★ 生殼第一道閘（--script 局實測）：is_instance_valid／is_inside_tree
	#   在「父連子一併 free」的中間態都會過，但變換已髒——掃描/拷 pose/
	#   讀 position 任何一個呼叫都刷 "!is_inside_tree"。所有對玩家子樹的
	#   存取必須全在這道閘之後。
	if _model_root == null or not is_instance_valid(_model_root) \
			or not _model_root.is_inside_tree() \
			or not _model_root.is_node_ready():
		_enabled = false
		return
	# 玩家骨架 + 源 glb 路徑（殼用同一 PackedScene 實例化）
	var src_skel: Skeleton3D = null
	var glb_path := ""
	var stack: Array[Node] = [_model_root]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		for c in n.get_children():
			stack.append(c)
		if n is Skeleton3D and src_skel == null:
			src_skel = n
		var mh := n as ModelHost
		if mh != null and mh.model_path != "":
			glb_path = mh.model_path
	if src_skel == null or glb_path == "":
		return
	# ★ load() 每次都要付一次 glb 解析（實測 366 萬字節 → 生殼幀 400ms+，
	# 整個翻滚過程卡成轉場）。PackedScene 不可變、跨實例安全 → 快取
	if _shell_scene == null:
		_shell_scene = load(glb_path)
	var ps: PackedScene = _shell_scene
	if ps == null:
		return
	var inst := ps.instantiate()
	# ★ 殼的根＝glb 的模型子樹（Rig），不含 glb 頂層 Node3D。實測（iter-23
	# 連環探針）：把 glb 頂層整個掛進主場景渲染不出來，同內容掛「自己的
	# 子節點」也出不來，唯獨頂層拆掉、模型子樹直接進樹＝正常出圖（紅殼
	# 探針 5700 像素實測）。glb 頂層是 glTF 節點圖的殘殼 transform，留著它
	# 整棵子樹在 gl_compatibility 下不出圖。
	var shell: Node3D = inst.get_child(0) as Node3D
	if shell == null:
		inst.free()
		return
	inst.remove_child(shell)
	inst.free()
	# 殼的骨架/網格收集
	var skel2: Skeleton3D = null
	var mats: Array[StandardMaterial3D] = []
	var s2: Array[Node] = [shell]
	while not s2.is_empty():
		var n: Node = s2.pop_back()
		for c in n.get_children():
			s2.append(c)
		if n is Skeleton3D and skel2 == null:
			skel2 = n
		var mi := n as MeshInstance3D
		if mi != null and mi.mesh != null and mi.mesh.get_surface_count() > 0:
			var mo := _shell_material()
			mats.append(mo)
			mi.material_override = mo
	if skel2 == null or skel2.get_bone_count() != src_skel.get_bone_count():
		shell.free()
		return
	# ★ detach 時機（--script 局實測）：is_instance_valid／is_inside_tree
	#   都過得了、讀 global_position 仍刷 "!is_inside_tree"——強參考在
	#   「父連子一併 free」的中間態會通過布爾檢查但 transform 已髒。
	#   這道閘必須在拷 pose 之前：src_skel 掛在 _model_root 底下同命，
	#   髒態下對它的子節點做任何 pose 呼叫照樣刷錯（實測 3 刷都在這）。
	if _model_root == null or not is_instance_valid(_model_root) \
			or not _model_root.is_inside_tree() \
			or not _model_root.is_node_ready():
		_enabled = false
		shell.free()
		return
	if src_skel == null or not is_instance_valid(src_skel):
		_enabled = false
		shell.free()
		return
	# 姿勢快照：逐骨拷貝當前 pose（殼自己的 AnimationPlayer 沒 play，不會蓋掉）。
	# ★ 順序（AU 探針 4 排列實測，gl_compatibility）：拷 pose → 關骨架
	# process → 釘世界變換 → add_child。骨架 process 關掉後不再自己重算
	# 蒙皮矩陣，若「先進樹」才拷 pose／釘 transform，蒙皮矩陣不會刷新，
	# 殼整個渲染不出（加釘關=9px、加關釘=0px vs 關釘加=275px）。
	# 留著每幀蒙皮是 gl_compatibility 大開銷，不能靠開 process 續命。
	for i in src_skel.get_bone_count():
		skel2.set_bone_pose_position(i, src_skel.get_bone_pose_position(i))
		skel2.set_bone_pose_rotation(i, src_skel.get_bone_pose_rotation(i))
		skel2.set_bone_pose_scale(i, src_skel.get_bone_pose_scale(i))
	skel2.set_physics_process(false)
	skel2.set_process(false)
	# 對齊玩家世界變換（ModelRoot 有 0.55 縮放）。
	# ★ 只取位置＋等縮、不取旋轉（BB 探針實測：帶玩家 yaw 的 basis 出圖
	# 5px，水平朝向 9px，相機同構 basis 289px）。殼是閃避殘影，視覺上只要
	# 出現在路徑上即可；且殼掛頂層場景（probe 模式=Window，是 World 的
	# 父節點），若沿玩家 global_transform 複製，World 的場景變換會被重複
	# 施加一次，位置整個飛出視錐（正式路徑 gold=0 的根因）。
	# ★ 先入樹再釘位置（--script 局實測）：殼未入樹時寫 global_position
	#   （setter 會遞迴求 global_transform）直接刷 "!is_inside_tree"；
	#   順序改成 add_child → 再釘，髒態讀取也發生在雙方都在樹內時。
	var scene: Node = _player
	while scene.get_parent() != null:
		scene = scene.get_parent()
	scene.add_child(shell)
	shell.global_position = _model_root.global_position
	shell.scale = _model_root.global_transform.basis.get_scale()
	_shells.append({ "node": shell, "mats": mats, "born": now })
	while _shells.size() > MAX_SHELLS:
		var old: Dictionary = _shells.pop_front()
		var nold := old.node as Node
		if is_instance_valid(nold):
			nold.queue_free()


func _shell_material() -> StandardMaterial3D:
	var mo := StandardMaterial3D.new()
	mo.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	# ★ 實測：ALPHA_SCISSOR 在 gl_compatibility 把整顆殼渲染成幾何撕裂色塊
	# （R 探針 MIX 實心＝完整剪影；S 探針 SCISSOR＋MIX＝撕裂）。
	# 殼要的是「看得見的金色影子」→ 實心 MIX，淡出靠色彩往背景色插值
	mo.blend_mode = BaseMaterial3D.BLEND_MODE_MIX
	mo.albedo_color = BASE_COLOR
	mo.emission_enabled = true
	mo.emission = Color(1.0, 0.7, 0.3)
	mo.emission_energy_multiplier = 0.6
	mo.cull_mode = BaseMaterial3D.CULL_DISABLED
	return mo
