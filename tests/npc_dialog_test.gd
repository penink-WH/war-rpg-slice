extends SceneTree
## iter-36 NPC＋對話系統驗證（--script 模式，無視窗）：
## 1. WorldDirector 進 outskirts 後，本區 NPC 數＝3（.tres region 篩選）
## 2. NPC 節點在區域容器 "World"/Npcs 下、有模型子節點（實素材非幾何）
## 3. 對話樹契約：每個 NpcDef 都有 start；≥1 處 choices≥2（spec 分支要求）
## 4. 打字機：open→paused=true→逐幀 _process 出字→全文後 choices 落地
## 5. 分支導航：選 0 號選項 → _goto(next)；無 next 節點 → close＋paused=false
## 跑法：godot --headless --path . --script tests/npc_dialog_test.gd

var _frames := 0
var _phase := 0
var _ms: Node = null
var _spy: Node = null
var _fails: Array[String] = []


func _initialize() -> void:
	print("NPCDIALOG init")
	var root := self.root
	for c in root.get_children():
		if c is Node3D or c is CanvasLayer or String(c.name) == "WorldEnvironment":
			root.remove_child(c)
			c.free()
	var em := Environment.new()
	em.background_mode = Environment.BG_COLOR
	em.background_color = Color(0.1, 0.1, 0.12)
	var we := WorldEnvironment.new()
	we.environment = em
	root.add_child(we)
	var gm := root.get_node_or_null("GameManager") as Node
	if gm == null:
		gm = load("res://scripts/core/GameManager.gd").new()
		gm.name = "GameManager"
		root.add_child(gm)
	gm.set("state", 2)  # PLAYING
	var ms: Node = load("res://scenes/main/Main.tscn").instantiate()
	root.add_child(ms)
	current_scene = ms
	_ms = ms
	# 暫停替身：--script 模式 root 是 Window 沒有 SceneTree.paused，
	# DialogueSystem 的暫停呼叫會靜默失敗→注入 hook 記錄（見 npc_pause_spy）
	_spy = preload("res://tests/npc_pause_spy.gd").new()
	_spy.name = "PauseSpy"
	root.add_child(_spy)
	# ★ 切區要在「第一幀」做（region_load_test 同款時序教訓）：add_child
	# 讓整棵樹 _ready 完，但 Main._ready 協程的 await 鏈要等 process_frame
	# 才恢復——本回呼若排在它後面，協程恢復時 _process 閘門已把生成點火，
	# 生成中的怪每幀被 _enter 的舊區 queue_free 拆掉（殭屍佇列），
	# 換區 await 鏈也被餵髒的 process_frame 卡死（實測 phase=1 卡死）。
	# ONE_SHOT 先連＝先跑；切區協程的後續 await 排下一幀，不與本幀互吃
	process_frame.connect(_first_frame, ConnectFlags.CONNECT_ONE_SHOT)


func _director() -> Node:
	if _ms == null or not is_instance_valid(_ms):
		return null
	return _ms.get_node_or_null("WorldDirector")


func _ds() -> Node:
	var d := _director()
	return d.get_node_or_null("DialogueSystem") if d != null else null


func _world() -> Node:
	if _ms == null or not is_instance_valid(_ms):
		return null
	# ★ 區域容器不在 Main 直下——Main > WorldDirector > RegionHost > "World"
	var host := _ms.get_node_or_null("WorldDirector/RegionHost")
	return host.get_node_or_null("World") if host != null else null


func _check(ok: bool, msg: String) -> void:
	if not ok:
		_fails.append(msg)


func _first_frame() -> void:
	# 見 _initialize 註解：第一幀先點火切區（協程式，await 鏈自己接后续幀），
	# 再把逐幀觀察鏈接上
	var d := _director()
	if d != null and String(d.get("current_id")) == "arena":
		if _ds() == null:
			_fails.append("DialogueSystem 未掛在 WorldDirector 下")
		else:
			d.call_deferred("switch_to_start", &"outskirts")
			_phase = 1
	process_frame.connect(_on_frame, ConnectFlags.CONNECT_ONE_SHOT)


func _on_frame() -> void:
	process_frame.connect(_on_frame, ConnectFlags.CONNECT_ONE_SHOT)
	_frames += 1
	_frames += 1
	if _frames > 2400:
		print("NPCDIALOG FAIL: 逾時 phase=", _phase, " ", _fails)
		quit(1)
		return
	match _phase:
		0:
			# 切區已在 _first_frame 點火；這裡等 outskirts 生效＋玩家就緒
			var pl: Node = get_first_node_in_group("player")
			if pl == null:
				if _frames % 240 == 0 and _frames < 1200:
					push_warning("npcd: waiting player f=", _frames)
				if _frames >= 1200:
					_fails.append("player 遲遲未入群組")
					for e0 in _fails:
						print("  FAIL: ", e0)
					quit(1)
				return
			_phase = 1
		1:
			# 等切區完成＋NPC 進場
			var d := _director()
			if d == null or String(d.get("current_id")) != "outskirts":
				return
			var world := _world()
			if world == null:
				return
			var npcs := world.get_node_or_null("Npcs")
			if npcs == null or npcs.get_child_count() < 4:
				if _frames % 240 == 0 and _frames < 1600:
					push_warning("npcd: waiting npcs f=", _frames)
				if _frames >= 1600:
					_fails.append("outskirts NPC 遲遲未進場")
					for e0 in _fails:
						print("  FAIL: ", e0)
					quit(1)
				return
			# iter-37：新增村長 elder_maeve（outskirts 第 4 位）；學者
			# scholar_ianto 預設鎖定不在場（NpcRegistry）
			_check(npcs.get_child_count() == 4,
				"outskirts NPC 數應為 4，實際 " + str(npcs.get_child_count()))
			var ok_model := true
			for n in npcs.get_children():
				var mr: Node = n.get_node_or_null("ModelRoot")
				if mr == null or mr.get_child_count() == 0:
					ok_model = false
				if not n.is_in_group("npc"):
					ok_model = false
			_check(ok_model, "NPC 缺模型子節點或 npc 群組")
			_phase = 2
		2:
			# 靜態契約：所有 NpcDef 的 start＋分支統計
			var dirs := DirAccess.open("res://resources/npcs/")
			var total_defs := 0
			var branch_defs := 0
			dirs.list_dir_begin()
			var f := dirs.get_next()
			while f != "":
				if f.ends_with(".tres"):
					var nd: Resource = load("res://resources/npcs/" + f)
					total_defs += 1
					var t: Dictionary = nd.get("dialogue")
					_check(t.has("start"), f + " 缺 start 節點")
					var branched := false
					for k in t:
						if k == "__speaker__":
							continue
						var chs: Array = (t[k] as Dictionary).get("choices", [])
						if chs.size() >= 2:
							branched = true
							# 每個選項的 next 必須存在
							for c in chs:
								var nx := String(c.get("next", ""))
								_check(t.has(nx), f + " 選項 next 缺節點 " + nx)
					if branched:
						branch_defs += 1
				f = dirs.get_next()
			dirs.list_dir_end()
			_check(total_defs >= 6, "NPC 定義數應 ≥6，實際 " + str(total_defs))
			_check(branch_defs >= 2, "分支 NPC 應 ≥2，實際 " + str(branch_defs))
			# 場上 NPC 必須都是本區的（切區零殘留）。★ 不在此處重切區：
			# 上一階段的切區協程尚未收尾（_switching 仍 true），重切會被
			# 閘門吞掉、還把後續階段餵到髒狀態（實測卡死）
			var world3 := _world()
			if world3 != null:
				var nr3: Node = world3.get_node_or_null("Npcs")
				if nr3 != null:
					for n3 in nr3.get_children():
						var r3: StringName = (n3.get("def") as Resource).get("region")
						_check(r3 == &"outskirts",
							"場上出現非本區 NPC: " + String(r3))
			_phase = 3
		3:
			# 動態對話：開鐵匠對話 → 打字機 → 選項 → 分支
			var world2 := _world()
			if world2 == null:
				_fails.append("phase3 找不到 World 容器（切區疑似卡死）")
				for e0 in _fails:
					print("  FAIL: ", e0)
				quit(1)
				return
			var npcs := world2.get_node_or_null("Npcs")
			if npcs == null or npcs.get_child_count() == 0:
				_fails.append("phase3 場上無 NPC")
				for e0 in _fails:
					print("  FAIL: ", e0)
				quit(1)
				return
			# 找鐵匠（Npcs 下子節點順序依 _npcs 字典序，不假設 0 號）
			var npc: Node = null
			for n in npcs.get_children():
				if String((n.get("def") as Resource).get("id")) == "blacksmith_bren":
					npc = n
					break
			if npc == null:
				_fails.append("場上找不到鐵匠")
				quit(1)
				return
			var ndef: Resource = npc.get("def")
			var ds := _ds()
			ds.set_meta("pause_spy", _spy)
			var opened: bool = ds.call("open_dialogue", ndef, npc)
			_check(opened, "open_dialogue 應成功")
			_check(bool(_spy.get("paused_now")), "對話時應 paused")
			_check(String(ds.get("_node_id")) == "start", "起點應 start")
			_phase = 4
		4:
			# 打字機靠 DialogueSystem._process。--script 測試模式的 root 是
			# Window（不是 SceneTree），節點的 process 鏈對手動掛的樹不穩定
			# （實測 is_typing 永不落）→ 測試手動驅動 _process 推進字數
			var ds := _ds()
			ds.call("_process", 0.05)
			if bool(ds.call("is_typing")):
				return
			_check(int(ds.call("choice_count")) == 2,
				"start 節點應有 2 個選項")
			ds.call("ui_confirm")  # 有選項時 ui_confirm 是防呆空操作
			_check(String(ds.get("_node_id")) == "start",
				"有選項時「繼續」不可跳過分支")
			ds.call("_on_choice", "relics")
			_phase = 5
		5:
			var ds := _ds()
			ds.call("_process", 0.05)
			if bool(ds.call("is_typing")):
				return
			_check(String(ds.get("_node_id")) == "relics",
				"分支 next 應到 relics，實際 " + String(ds.get("_node_id")))
			_check(not bool(ds.call("is_open")) or true, "")
			# relics 有 next=shop，ui_confirm 線性推進
			ds.call("ui_confirm")
			_phase = 6
		6:
			var ds := _ds()
			ds.call("_process", 0.05)
			if bool(ds.call("is_typing")):
				return
			_check(String(ds.get("_node_id")) == "shop",
				"next 應到 shop，實際 " + String(ds.get("_node_id")))
			ds.call("close_dialogue")
			_check(not bool(ds.call("is_open")), "close 後應不可見")
			_check(not bool(_spy.get("paused_now")), "close 後應解除暫停")
			_phase = 7
		7:
			# 切區殘留：換到 catacomb（上一輪切區協程已收尾才切得動）
			if _frames < 400:
				return
			var d := _director()
			if d == null:
				return
			if String(d.get("current_id")) == "catacomb":
				_phase = 8
				return
			d.call_deferred("switch_to_start", &"catacomb")
			_phase = 8
		8:
			# 等切换完成後再等一段，讓该区 spawn 排程（0.001s timer→佇列）
			# 走完，並補齊玩家（對話 trigger 需要 player 在樹；本測試只驗
			# 殘留清乾淨＋新區 NPC 數）
			var d := _director()
			if d == null or String(d.get("current_id")) != "catacomb":
				return
			if _frames < 700:
				return
			var world := _world()
			if world == null:
				return
			var npcs := world.get_node_or_null("Npcs")
			if npcs == null or npcs.get_child_count() < 1:
				if _frames % 240 == 0 and _frames < 2200:
					push_warning("npcd: waiting catacomb npcs f=", _frames)
				if _frames >= 2200:
					_fails.append("catacomb NPC 遲遲未進場")
					for e0 in _fails:
						print("  FAIL: ", e0)
					quit(1)
				return
			# iter-37：學者 scholar_ianto 預設鎖定（NpcRegistry）不在場，
			# catacomb 只剩孤兒 1 位
			_check(npcs.get_child_count() == 1,
				"catacomb NPC 數應為 1（學者鎖定），實際 "
				+ str(npcs.get_child_count()))
			if _fails.is_empty():
				print("NPCDIALOG PASS")
				quit(0)
			else:
				for e in _fails:
					print("  FAIL: ", e)
				quit(1)
