extends Node
## 任務系統（iter-37）：資料驅動的任務鏈收發器。
##
## 定位：autoload（GameManager 之後），普通 Node、不暂停。所有任務定義在
## resources/quests/*.tres，數值與目標全在資源檔——本腳本零遊戲數值
## （分層鐵律）。
##
## 計數契約（與 iter-35 帳務紀律同構，零侵入既有系統）：
##   - 獵殺類：只用「殲滅增量事件」monster_died(m, kind)。場上死亡
##     （on_monster_died）與區外佈防怪死亡（take_offregion_kill）兩條
##     入帳路徑都在去重後發同一訊號，且只在真正死亡入帳時發（epoch
##     閘＋slain_counted 去重之後），切區/換場 free 的殭屍帳不會進來。
##     ★ 不能用 slain 總數做差：新區 grant 灌 total 時未死額灌水，
##     任何「總數快照差值」都會把未探明額算成進度。接取前的殲滅
##     不算進度（接取時清零，之後每條死亡帳 +1）。
##   - 收物類：item_collected 增量＋接取時用 relics_collected 補基線
##     （聖物是絕對計數，無灌帳問題）。
##   - quest_completed 由本系統經 GameManager 發射（舊預留訊號的實裝）。
##   - NPC 對話選項 metadata "quest:<id>:accept|turnin" →
##     DialogueSystem.quest_action → InteractGate 轉接 accept/turn_in。
##
## 任務生命週期：LOCKED（前置未清）→ AVAILABLE（NPC 可派）→ ACTIVE（已接）
##   → COMPLETE（達標可交付）→ DONE（已結算獎勵）。
## 接取來源：NPC 對話選項（唯一途徑，符合「NPC 派工」直覺）。

signal quest_started(quest_id: StringName)
signal quest_progressed(quest_id: StringName, current: int, goal: int)
signal quest_ready(quest_id: StringName)  ## 達標可交付（尚未結算）

const QUEST_DIR := "res://resources/quests"

var defs := {}  # id -> QuestDef
var state := {}  # id -> {"stage": StringName, "progress": int, "turn_ins": int}


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_DISABLED
	var gm := get_node_or_null("/root/GameManager")
	if gm != null:
		gm.item_collected.connect(_on_item_collected)
		gm.monster_died.connect(_on_monster_died)
	_scan_defs()


func _scan_defs() -> void:
	defs.clear()
	var dir := DirAccess.open(QUEST_DIR)
	if dir == null:
		push_warning("QuestSystem: 找不到 %s" % QUEST_DIR)
		return
	dir.list_dir_begin()
	var f := dir.get_next()
	while f != "":
		# ★ 匯出後 PCK 檔名是 foo.tres.remap（get_extension()=="remap"）：
		# 不剝掉就整個任務表掃不到（2026-12-18 實機踩雷）。
		var base := f.trim_suffix(".remap")
		if not dir.current_is_dir() and base.get_extension() == "tres":
			var q: Resource = load(QUEST_DIR + "/" + base)
			if q != null and String(q.get("id")) != "":
				defs[String(q.get("id"))] = q
				# 有前置的任務起點是 LOCKED，前置 DONE 後放行
				var start_stage: StringName = &"LOCKED" \
					if not q.requires.is_empty() else &"AVAILABLE"
				state[String(q.get("id"))] = {
					"stage": start_stage, "progress": 0, "turn_ins": 0}
		f = dir.get_next()
	dir.list_dir_end()


## ── 查詢 ──────────────────────────────────────────────────────────

func get_stage(id: String) -> StringName:
	return state.get(id, {}).get("stage", &"LOCKED")


func get_progress(id: String) -> int:
	return int(state.get(id, {}).get("progress", 0))


func can_accept(id: String) -> bool:
	return state.has(id) and get_stage(id) == &"AVAILABLE" \
		and _pre_met(id)


func can_turn_in(id: String) -> bool:
	return state.has(id) and get_stage(id) == &"COMPLETE"


## 前置任務（requires）全部 DONE 才算可接
func _pre_met(id: String) -> bool:
	var q: Resource = defs.get(id)
	if q == null:
		return false
	for req in q.requires:
		if get_stage(String(req)) != &"DONE":
			return false
	return true


## NPC 可交付清單（對話選單用）：可接
func acceptables_for(npc_id: String) -> Array:
	var out: Array = []
	for id in defs:
		if String(defs[id].get("npc_id")) == npc_id and can_accept(id):
			out.append(id)
	return out


## NPC 可結算清單
func turn_ins_for(npc_id: String) -> Array:
	var out: Array = []
	for id in defs:
		if String(defs[id].get("npc_id")) == npc_id and can_turn_in(id):
			out.append(id)
	return out


## ── 生命週期 ──────────────────────────────────────────────────────

func accept(id: String) -> bool:
	if not can_accept(id):
		return false
	state[id]["stage"] = &"ACTIVE"
	quest_started.emit(StringName(id))
	_sync_progress(id)
	return true


func turn_in(id: String) -> bool:
	if not can_turn_in(id):
		return false
	var q: Resource = defs[id]
	state[id]["stage"] = &"DONE"
	state[id]["turn_ins"] = int(state[id]["turn_ins"]) + 1
	if q.unlock_npc_id != &"":
		var ns := get_node_or_null("/root/NpcRegistry")
		if ns != null:
			ns.call("unlock", String(q.unlock_npc_id))
	# ★ 前置放行：本任務完成後，依賴它的下環任務從 LOCKED 轉可派
	for rid in state:
		if get_stage(rid) == &"LOCKED" and _pre_met(rid):
			state[rid]["stage"] = &"AVAILABLE"
	# ★ 結算順序：台詞要反映「交付之後」的解鎖結果（交付節點在動作後、
	# _goto 渲染前才被 quest_node_text 覆蓋），所以先解鎖再取台詞。
	# quest_completed 在解鎖全部完成後才發——旁觀者看到的世界是結算後的
	var extra := ""
	if q.unlock_npc_id != &"":
		extra = "\n%s 出現在城鎮了。" % _npc_name(String(q.unlock_npc_id))
	var gm := get_node_or_null("/root/GameManager")
	if gm != null:
		gm.quest_completed.emit(StringName(id))
	_last_turn_in_note = String(q.turn_in_text) + extra
	return true


var _last_turn_in_note := ""


func _npc_name(nid: String) -> String:
	var dir := DirAccess.open("res://resources/npcs/")
	if dir == null:
		return nid
	dir.list_dir_begin()
	var f := dir.get_next()
	while f != "":
		var base := f.trim_suffix(".remap")
		if not dir.current_is_dir() and base.get_extension() == "tres":
			var nd: Resource = load("res://resources/npcs/" + base)
			if nd != null and String(nd.get("id")) == nid:
				dir.list_dir_end()
				return String(nd.get("display_name"))
		f = dir.get_next()
	dir.list_dir_end()
	return nid


## ── 進度 ──────────────────────────────────────────────────────────

func _on_monster_died(_m: Node, kind: String) -> void:
	_advance_kills(kind)


func _advance_kills(kind: String) -> void:
	for id in state:
		if get_stage(id) != &"ACTIVE":
			continue
		var q: Resource = defs[id]
		if String(q.goal_type) != "kill":
			continue
		var target := String(q.goal_target)
		if target != "" and kind != target:
			continue
		_bump(id, 1)


func _on_item_collected(_name: String, _count: int) -> void:
	for id in state:
		if get_stage(id) != &"ACTIVE":
			continue
		var q: Resource = defs[id]
		if String(q.goal_type) == "collect":
			_bump(id, 1)


func _bump(id: String, n: int) -> void:
	var q: Resource = defs[id]
	var st: Dictionary = state[id]
	var before: int = int(st["progress"])
	st["progress"] = mini(int(q.goal_count), before + n)
	if int(st["progress"]) != before:
		quest_progressed.emit(
			StringName(id), int(st["progress"]), int(q.goal_count))
	if int(st["progress"]) >= int(q.goal_count):
		st["stage"] = &"COMPLETE"
		quest_ready.emit(StringName(id))


## 收物任務的進度基線同步（接取時把已收聖物算成進度——聖物是絕對計數）
func _sync_progress(id: String) -> void:
	var q: Resource = defs[id]
	if String(q.goal_type) == "collect":
		var gm := get_node_or_null("/root/GameManager")
		if gm != null:
			var have: int = mini(int(q.goal_count), int(gm.relics_collected))
			if have > int(state[id]["progress"]):
				_bump(id, have - int(state[id]["progress"]))


## ── 對話掛鉤（DialogueSystem.open_dialogue 呼叫）─────────────────
## 回傳覆蓋對話樹（含派工/結算選項），不回傳（空 dict）＝用 NPC 原樹。
## 規則：
##   - 該 NPC 有可結算任務 → 頂端插「交付：…」（next 指 turnin 節點）
##   - 有可接任務 → 插「委託：…」（metadata quest:<id>:accept）
##   - 原樹 start 保留；動態節點用唯一 id 不覆蓋原樹
func npc_dialogue(npc_def: Resource) -> Dictionary:
	var nid := String(npc_def.id)
	var accept_ids := acceptables_for(nid)
	var turn_ids := turn_ins_for(nid)
	if accept_ids.is_empty() and turn_ids.is_empty():
		return {}
	var tree: Dictionary = npc_def.dialogue.duplicate(true)
	var start: Dictionary = tree.get("start", {}).duplicate(true)
	var choices: Array = start.get("choices", []).duplicate(true)
	for qid in turn_ids:
		var q: Resource = defs[qid]
		choices.push_front({
			"text": "交付：%s" % q.display_name,
			"next": "quest_turnin_" + String(qid),
			"meta": QUEST_META + String(qid) + ":turnin",
		})
		# 交付節點：結算台詞在選項確認、任務動作執行後由
		# quest_node_text() 覆蓋（成功給 turn_in_text／失敗給擋台詞），
		# 這裡先放佔位文本，next 空＝交付完直接收尾
		tree["quest_turnin_" + String(qid)] = {
			"text": "……", "next": "",
		}
	for qid in accept_ids:
		var q2: Resource = defs[qid]
		choices.append({
			"text": "委託：%s" % q2.display_name,
			"next": "quest_accept_" + String(qid),
			"meta": QUEST_META + String(qid) + ":accept",
		})
		tree["quest_accept_" + String(qid)] = {
			"text": String(q2.description),
			"next": "",
		}
	start["choices"] = choices
	tree["start"] = start
	return tree


## 選項 metadata 前綴（與 DialogueSystem.QUEST_META_PREFIX 同值，
## 這裡自持常數避免 preload 依賴——DialogueSystem 反過來不認得本系統）
const QUEST_META := "quest:"


## 任務動作的台詞覆蓋：玩家選了接取/交付後，把對應節點的 text 換成
## 成功／失敗語（例如階段不符、獎勵已領）。只改複製樹，不碰 .tres
func quest_node_text(quest_id: String, action: String, ok: bool) -> String:
	var q: Resource = defs.get(quest_id)
	if q == null:
		return ""
	if action == "accept":
		return "好，這件事就拜託你了。" if ok else "你現在還有更要緊的事。"
	var t := String(q.turn_in_text)
	if action == "turnin":
		# 交付成功：用 turn_in() 剛寫好的備註（含解鎖提示）
		if ok and _last_turn_in_note != "":
			return _last_turn_in_note
		if t != "":
			return t
		return "多謝相助，這份報酬請收下。" if ok else \
			"條件還沒達成，先把手上的事辦完。"
	return ""


## ── 存檔 ──────────────────────────────────────────────────────────

func snapshot() -> Dictionary:
	var out := {}
	for id in state:
		# ★ 只寫交付次數不寫 stage 以外內部欄位名稱漂移的空間：turn_ins
		# 是 int，過 JSON 回 float，讀取端一律 int(float(...))
		out[id] = {
			"stage": String(state[id]["stage"]),
			"progress": int(state[id]["progress"]),
			"turn_ins": int(state[id].get("turn_ins", 0)),
		}
	return out


## 讀檔回填（SaveSystem 契約：只還原有定義的任務，未知 id 忽略。
## JSON 把 stage 洗成 String、數字洗成 float——一律經 StringName/int(float)）
func restore_all(data: Dictionary) -> void:
	for id in data:
		if not state.has(id):
			continue
		var rec: Dictionary = data[id]
		state[id]["stage"] = StringName(String(rec.get("stage", "AVAILABLE")))
		state[id]["progress"] = int(float(rec.get("progress", 0)))
		state[id]["turn_ins"] = int(float(rec.get("turn_ins", 0)))


## ── 測試注入（--script 模式驗收用）──────────────────────────────
## 只覆蓋 defs/state，不動帳務訊號；測完 reset_test_defs() 復原
func set_test_defs(list: Array) -> void:
	defs.clear()
	state.clear()
	for q in list:
		defs[String(q.id)] = q
		var start_stage: StringName = &"LOCKED" \
			if not q.requires.is_empty() else &"AVAILABLE"
		state[String(q.id)] = {
			"stage": start_stage, "progress": 0, "turn_ins": 0}


func reset_test_defs() -> void:
	_scan_defs()
