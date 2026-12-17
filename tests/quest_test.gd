extends SceneTree
## iter-37 任務系統驗證（--script 模式，無視窗）。
##
## 驗收面（全部走正式資料：resources/quests/*.tres 由 autoload 自掃）：
## 1. 圖譜契約：任務數 ≥7；每個 npc_id 存在於 npcs/*.tres；requires 引用的
##    id 都存在；goal_type ∈ {kill, collect}；kill 的 goal_target ∈
##    {warrior, mage, boss, ""}
## 2. 生命週期：LOCKED 需前置 DONE 才放行（accept 被擋 → turn_in 後可接）
## 3. 獵殺計數：GameManager.monster_died 增量（含 kind 過濾）；
##    重複死亡帳（slain_counted 去重前的重複呼叫）不重複計——直接打
##    monster_died 訊號模擬入帳帳務
## 4. 收物計數：item_collected 增量；接取時以 relics_collected 補基線
## 5. 對話掛鉤：open_dialogue 的樹含「委託：」選項＋meta 契約；
##    _on_choice(meta) 執行接取、台詞覆蓋
## 6. 存檔往返：SaveSystem.save_game → load_game → apply_quest_state
##    （真檔真往返，含 NPC 名冊 unlocked_ids 正向日誌）
##
## 跑法：godot --headless --path . --script tests/quest_test.gd
## ★ 本測試會寫 user://save1.json，結束前刪除（save_test 同款清理）

var _frames := 0
var _phase := 0
var _fails: Array[String] = []
var _qs: Node = null
var _gm: Node = null
var _ns: Node = null


func _check(ok: bool, msg: String) -> void:
	if not ok:
		_fails.append(msg)


func _initialize() -> void:
	print("QUEST init")
	# ★ --script 模式下 SceneTree.root 是 Window，autoload 掛在引擎自建的
	# 根 Viewport（"Root"）下，且要等第一幀才進樹完畢（iter-36 時序教訓）。
	# 所有段落推到 _first_frame（ONE_SHOT process_frame）之後跑
	process_frame.connect(_first_frame, ConnectFlags.CONNECT_ONE_SHOT)


func _child_names(n: Node) -> String:
	var out := ""
	for c in n.get_children():
		out += String(c.name) + " "
	return out


func _first_frame() -> void:
	# ★ 找 autoload 不靠 root 型別推測（--script 模式 root 是 Window、
	# autoload 掛引擎自建根 Viewport「Root」）：對每個候選根試取
	for cand in [root, root.get_node_or_null("Root"),
			root.get_node_or_null("Root/Main")]:
		if cand == null:
			continue
		_gm = cand.get_node_or_null("GameManager")
		_qs = cand.get_node_or_null("QuestSystem")
		_ns = cand.get_node_or_null("NpcRegistry")
		if _gm != null and _qs != null and _ns != null:
			break
	if _gm == null or _qs == null or _ns == null:
		# 除錯：把根樹打出來，下次失敗直接看結構不用猜
		print("QUEST DBG root=", root, " children:")
		for c in root.get_children():
			print("  ", c, " -> ", _child_names(c))
		print("QUEST FAIL: autoload 缺失 gm=", _gm, " qs=", _qs, " ns=", _ns)
		quit(1)
		return
	_run_static()
	_run_lifecycle()
	_run_dialogue()
	_run_save_roundtrip()
	_cleanup_save()
	if _fails.is_empty():
		print("QUEST PASS")
		quit(0)
	else:
		for e in _fails:
			print("  FAIL: ", e)
		quit(1)


## ── 1. 圖譜契約（純同步，不需要幀）──────────────────────────────
func _run_static() -> void:
	_check(_qs.defs.size() >= 7,
		"任務數應 ≥7，實際 " + str(_qs.defs.size()))
	# npc id 全集
	var npc_ids := {}
	var ndir := DirAccess.open("res://resources/npcs/")
	ndir.list_dir_begin()
	var f := ndir.get_next()
	while f != "":
		if f.ends_with(".tres"):
			var nd: Resource = load("res://resources/npcs/" + f)
			if nd != null:
				npc_ids[String(nd.get("id"))] = true
		f = ndir.get_next()
	ndir.list_dir_end()
	var unlock_used := 0
	for id in _qs.defs:
		var q: Resource = _qs.defs[id]
		_check(npc_ids.has(String(q.get("npc_id"))),
			String(id) + " 的 npc_id 不存在: " + String(q.get("npc_id")))
		_check(String(q.get("goal_type")) in ["kill", "collect"],
			String(id) + " goal_type 非法")
		_check(String(q.get("goal_target")) in
				["warrior", "mage", "boss", ""],
			String(id) + " goal_target 非法: " + String(q.get("goal_target")))
		for req in q.get("requires"):
			_check(_qs.defs.has(String(req)),
				String(id) + " requires 引用不存在的任務: " + String(req))
		if String(q.get("unlock_npc_id")) != "":
			unlock_used += 1
			_check(npc_ids.has(String(q.get("unlock_npc_id"))),
				String(id) + " unlock_npc_id 不存在")
	_check(unlock_used >= 1, "應至少有 1 個任務解鎖 NPC")
	# 開局可派（無前置）的任務至少 3 個：任務鏈要有多條起點
	var open_starts := 0
	for id in _qs.defs:
		if (_qs.defs[id].get("requires") as Array).is_empty():
			open_starts += 1
	_check(open_starts >= 3, "無前置起點應 ≥3，實際 " + str(open_starts))


## ── 2/3/4. 生命週期＋計數（注入測試任務，測完復原真圖譜）────────
func _run_lifecycle() -> void:
	var real_defs: Dictionary = _qs.defs.duplicate()
	var real_state: Dictionary = _qs.state.duplicate(true)
	var kill_q := _mk("t_kill", "測試獵殺", "kill", "warrior", 2, [], "")
	var any_q := _mk("t_any", "測試任意殲滅", "kill", "", 1, [], "")
	var col_q := _mk("t_col", "測試收物", "collect", "", 2, [], "")
	var chain_q := _mk("t_chain", "測試下環", "kill", "", 1,
		[StringName("t_kill")], "")
	_qs.set_test_defs([kill_q, any_q, col_q, chain_q])

	# 生命週期：鏈上任務 LOCKED，accept 必須被擋
	_check(_qs.get_stage("t_chain") == &"LOCKED", "前置未清應 LOCKED")
	_check(not _qs.accept("t_chain"), "LOCKED 不應可接")
	# 接取獵殺任務
	_check(_qs.accept("t_kill"), "無前置應可接")
	_check(_qs.get_stage("t_kill") == &"ACTIVE", "接取後應 ACTIVE")
	_check(not _qs.accept("t_kill"), "重複接取應被擋")
	# kind 過濾：mage 帳不計入 warrior 任務
	_gm.monster_died.emit(null, "mage")
	_check(_qs.get_progress("t_kill") == 0, "mage 帳不應計入 warrior 任務")
	_gm.monster_died.emit(null, "warrior")
	_check(_qs.get_progress("t_kill") == 1, "warrior 帳應 +1")
	_gm.monster_died.emit(null, "warrior")
	_check(_qs.get_stage("t_kill") == &"COMPLETE", "達標應 COMPLETE")
	_gm.monster_died.emit(null, "warrior")
	_check(_qs.get_progress("t_kill") == 2, "達標後進度不超發")
	_check(not _qs.accept("t_kill"), "COMPLETE 不應再接取")
	# 交付 → DONE → 下環放行
	_check(_qs.turn_in("t_kill"), "COMPLETE 應可交付")
	_check(_qs.get_stage("t_kill") == &"DONE", "交付後應 DONE")
	_check(not _qs.turn_in("t_kill"), "重複交付應被擋")
	_check(_qs.get_stage("t_chain") == &"AVAILABLE", "前置 DONE 後應放行")
	# 任意種任務：區外帳 kind="" 也計入
	_check(_qs.accept("t_any"), "任意種應可接")
	_gm.monster_died.emit(null, "")
	_check(_qs.get_progress("t_any") == 1, "kind 空帳應計入任意種任務")
	_check(_qs.get_stage("t_any") == &"COMPLETE", "任意種達標")
	# 收物：接取時基線快照（已收 1 顆 → 進度直接 1）
	_gm.relics_collected = 1
	_check(_qs.accept("t_col"), "收物任務應可接")
	_check(_qs.get_progress("t_col") == 1, "接取時應補基線 1")
	_gm.item_collected.emit("relic", 2)
	_check(_qs.get_progress("t_col") == 2, "item_collected 應 +1")
	_check(_qs.get_stage("t_col") == &"COMPLETE", "收物達標")
	# 未達標不可交付
	_check(not _qs.turn_in("t_chain"), "未接取的任務不可交付")

	# 還原真圖譜
	_qs.defs = real_defs
	_qs.state = real_state


func _mk(id: String, name_: String, gt: String, target: String,
		goal: int, requires_: Array, unlock: String) -> Resource:
	var q: Resource = load("res://scripts/world/QuestDef.gd").new()
	q.set("id", StringName(id))
	q.set("display_name", name_)
	q.set("description", "測試用任務")
	q.set("npc_id", &"blacksmith_bren")
	q.set("goal_type", gt)
	q.set("goal_target", target)
	q.set("goal_count", goal)
	# ★ 必須 Array[StringName]：@export typed array 收到普通 Array 時
	# 整筆賦值靜默失敗（實測 requires 恆空、LOCKED 全變 AVAILABLE）
	var req := Array(requires_, TYPE_STRING_NAME, &"", "")
	q.set("requires", req)
	q.set("unlock_npc_id", StringName(unlock))
	q.set("turn_in_text", "測試交付完成。")
	return q


## ── 5. 對話掛鉤（QuestSystem hook ＋ 真 DialogueSystem）───────────
## 真 DialogueSystem 掛 WorldDirector 下、要進樹才 _ready；--script 模式
## 引擎不觸發手動 add_child 的根節點 _ready，但子節點照觸發（iter-16 教訓）。
var _ms: Node = null
var _spy: Node = null
var _ds_host: Node = null


func _ensure_ds() -> Node:
	if _ms == null:
		var root := self.root
		# 清掉引擎 boot 殘留的 3D/環境節點，避免 Main 的 WorldEnvironment 衝突
		for c in root.get_children():
			if c is Node3D or c is CanvasLayer or String(c.name) == "WorldEnvironment":
				root.remove_child(c)
				c.free()
		_spy = preload("res://tests/npc_pause_spy.gd").new()
		_spy.name = "PauseSpy"
		root.add_child(_spy)
		_ms = load("res://scenes/main/Main.tscn").instantiate()
		root.add_child(_ms)
		current_scene = _ms
	var wd: Node = _ms.get_node_or_null("WorldDirector")
	return wd.get_node_or_null("DialogueSystem") if wd != null else null


func _run_dialogue() -> void:
	var ds := _ensure_ds()
	_check(ds != null, "DialogueSystem 找不到")
	if ds == null:
		return
	# 用真圖譜：衛兵阿爾迪克有「城門的警報」（無前置 kill warrior×3）
	_check(_qs.get_stage("guard_watch") == &"AVAILABLE",
		"衛兵主線第一環開局應可派")
	var nd: Resource = load("res://resources/npcs/GuardAldic.tres")
	var tree: Dictionary = _qs.npc_dialogue(nd)
	_check(not tree.is_empty(), "有可接任務時 npc_dialogue 應回覆蓋樹")
	var start: Dictionary = tree.get("start", {})
	var choices: Array = start.get("choices", [])
	var accept_found := false
	for c in choices:
		var meta := String(c.get("meta", ""))
		if meta == "quest:guard_watch:accept":
			accept_found = true
			_check(String(c.get("text", "")).begins_with("委託："),
				"派工選項文字應以「委託：」開頭")
			var nid2 := String(c.get("next", ""))
			_check(tree.has(nid2), "派工 next 節點應存在")
	_check(accept_found, "start 應含 guard_watch 派工選項")
	# 原樹節點保留（覆蓋是附加不是替換）
	_check(tree.has("arena"), "原對話樹節點 arena 應保留")
	# 真 DialogueSystem：open → 動態樹生效 → 打字機手動驅動 → 選派工選項
	ds.set_meta("pause_spy", _spy)
	var opened: bool = ds.call("open_dialogue", nd, null)
	_check(opened, "open_dialogue 應成功")
	_check(String(ds.get("_node_id")) == "start", "起點應 start")
	var td: Dictionary = ds.get("_tree_data")
	_check(String(td.get("__speaker__", "")) == "衛兵阿爾迪克",
		"動態樹應保留說話人名")
	var meta_found := false
	for c in (td.get("start", {}) as Dictionary).get("choices", []):
		if String(c.get("meta", "")) == "quest:guard_watch:accept":
			meta_found = true
	_check(meta_found, "open 後的樹應含派工 metadata")
	ds.call("_process", 0.05)  # 打字機推完（--script 無幀驅動，手動）
	# 選派工選項 → accept 執行＋台詞覆蓋（next 節點 text 換成接取語）
	ds.call("_on_choice", "quest_accept_guard_watch",
		"quest:guard_watch:accept")
	_check(_qs.get_stage("guard_watch") == &"ACTIVE",
		"_on_choice 應執行接取")
	var shown: String = String(ds.get("_full_text"))
	_check(shown == "好，這件事就拜託你了。",
		"接取後台詞應覆蓋，實際: " + shown)
	ds.call("close_dialogue")
	_check(not bool(ds.call("is_open")), "close 後應關閉")
	_check(not bool(_spy.get("paused_now")), "close 後應解除暫停")
	# 接取後 npc_dialogue 不再派同一件
	var tree2: Dictionary = _qs.npc_dialogue(nd)
	for c in (tree2.get("start", {}) as Dictionary).get("choices", []):
		_check(String(c.get("meta", "")) != "quest:guard_watch:accept",
			"已接取不應再派工")
	# 交付台詞契約
	_check(_qs.quest_node_text("guard_watch", "accept", false) != "",
		"接取失敗也要有台詞")
	_check(_qs.quest_node_text("nope", "accept", true) == "",
		"未知任務回空字串")
	# 交付全流程：模擬殺氣 3 隻 warrior → COMPLETE → 開對話選交付
	for _i in 3:
		_gm.monster_died.emit(null, "warrior")
	_check(_qs.get_stage("guard_watch") == &"COMPLETE", "3 殺後應 COMPLETE")
	var opened2: bool = ds.call("open_dialogue", nd, null)
	_check(opened2, "交付階段應可開對話")
	var td2: Dictionary = ds.get("_tree_data")
	var turn_meta := ""
	for c in (td2.get("start", {}) as Dictionary).get("choices", []):
		if String(c.get("meta", "")).begins_with("quest:guard_watch:turnin"):
			turn_meta = String(c.get("next", ""))
	_check(turn_meta != "", "COMPLETE 後應有交付選項")
	ds.call("_process", 0.05)
	ds.call("_on_choice", turn_meta, "quest:guard_watch:turnin")
	_check(_qs.get_stage("guard_watch") == &"DONE", "交付後應 DONE")
	_check(String(ds.get("_full_text")).begins_with(
		"三具骷髏"), "交付台詞應是 turn_in_text，實際: "
		+ String(ds.get("_full_text")))
	ds.call("close_dialogue")


## ── 6. 存檔往返（真 SaveSystem：寫檔 → 讀檔 → apply_quest_state）──
func _run_save_roundtrip() -> void:
	_check(_ns.is_unlocked("blacksmith_bren"), "鐵匠開局應解鎖")
	_check(not _ns.is_unlocked("scholar_ianto"), "學者開局應鎖定")
	# 名冊語意：解鎖→進 unlocked_ids（正向日誌）；apply_unlocked 能鎖回
	_ns.unlock("scholar_ianto")
	_check(_ns.is_unlocked("scholar_ianto"), "unlock 後應解鎖")
	_check(_ns.call("unlocked_ids").has("scholar_ianto"),
		"已解鎖應進 unlocked_ids")
	# ★ 契約（iter-37 定案）：apply_unlocked 的 ids＝「已解鎖」名單
	# （存檔欄 npcs_unlocked）。空名單＝全鎖回預設態；含 id＝該 NPC 保持解鎖
	_ns.call("apply_unlocked", ["scholar_ianto"])
	_check(_ns.is_unlocked("scholar_ianto"),
		"apply_unlocked 含 id 應保持解鎖")
	_ns.call("apply_unlocked", [])
	_check(not _ns.is_unlocked("scholar_ianto"),
		"apply_unlocked 空名單＝鎖回預設態")
	# 名單外 id 無效果（向前相容：只影響 DEFAULT_LOCKED 的換算）
	_ns.call("apply_unlocked", ["scholar_ianto", "ghost_npc"])
	_check(_ns.is_unlocked("scholar_ianto"), "名單含幽靈 id 不應影響他人")
	_ns.call("apply_unlocked", ["scholar_ianto"])
	# 任務帳變動（對話段交付的 guard_watch 保持 DONE）
	_gm.monster_died.emit(null, "mage")
	var snap: Dictionary = _qs.snapshot()
	_check(int(snap["guard_watch"]["turn_ins"]) == 1, "快照交付次數應 1")
	# 真存檔往返回路：直接走正式 SaveSystem.save_game（class_name 靜態工具，
	# 非 autoload）。scene_root 傳 null——玩家欄位跳過，任務/NPC 欄照寫；
	# 進度用 GameManager 目前狀態（_ms 場景的玩家不進存檔不影響驗收面）
	var saved: bool = SaveSystem.save_game(null, _gm, "")
	_check(saved, "save_game 應成功")
	_check(SaveSystem.has_save(), "has_save 應為真")
	var data: Variant = SaveSystem.load_game()
	_check(data != null, "load_game 應回 dict")
	# JSON 把 StringName 洗成 String、數字洗成 float——回填端要吃得下
	var qs_field: Dictionary = data.get("quests", {})
	_check(String(qs_field.get("guard_watch", {}).get("stage", ""))
			== "DONE", "存檔內 stage 應序列化成 DONE")
	# 打髒再經正式入口回填（存檔時學者已解鎖 → npcs_unlocked 含它，
	# apply_quest_state 應讓它保持解鎖）
	_qs.state["guard_watch"] = {"stage": &"LOCKED", "progress": 0,
		"turn_ins": 0}
	_ns.call("apply_unlocked", [])
	SaveSystem.apply_quest_state(data)
	_check(_qs.get_stage("guard_watch") == &"DONE", "讀檔後應 DONE")
	_check(_qs.get_progress("guard_watch") == 3, "讀檔後進度應 3")
	_check(_ns.is_unlocked("scholar_ianto"),
		"存檔時已解鎖 → apply_quest_state 應還原解鎖")
	# 未知 id 容忍
	_qs.restore_all({"ghost": {"stage": "ACTIVE", "progress": 3}})
	_check(not _qs.state.has("ghost"), "未知任務 id 應忽略")
	# 還原：清掉測試痕跡（正式局不該帶著 t_* 走），圖譜回開局態
	_qs.reset_test_defs()


func _cleanup_save() -> void:
	var d := DirAccess.open("user://")
	if d != null and d.file_exists("save1.json"):
		d.remove("save1.json")


func _process(_d: float) -> bool:
	# 本測試全部同步完成（_initialize 內跑完四段並 quit）；這裡只是
	# 保險絲——如果哪天改成幀驅動而忘了 quit，600 幀內強制失敗
	_frames += 1
	if _frames > 600:
		print("QUEST FAIL: 逾時 phase=", _phase)
		quit(1)
	return false

