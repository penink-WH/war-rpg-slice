class_name SaveSystem
## 存檔／讀檔：JSON 寫 user://save1.json。
## 只存可持續狀態（主角 HP/魔力、已拾圣物、已擊殺數、累計進度），
## 怪物與聖物的「本局佈局」由 reload 重建，讀檔後由 GameManager 對帳扣減。

const SAVE_PATH := Constants.SAVE_PATH
const SAVE_VERSION := 1


static func has_save() -> bool:
	return FileAccess.file_exists(SAVE_PATH)


## 存目前局勢。player 允许为 null（死亡後存檔只剩进度）。
## gm 為 GameManager autoload（由呼叫端傳入）：static 函式內不能直接引用
## autoload 單例名——--script 模式下它不在全域命名空間。
static func save_game(player: Node, gm: Node, region_id: String = "") -> bool:
	var data := {
		"version": SAVE_VERSION,
		"saved_at": Time.get_datetime_string_from_system(),
		"relics_collected": gm.relics_collected,
		# iter-35：killed＝全圖已殲滅（場上死亡＋區外殲滅，_slain_total）。
		# 不能用 total−alive：total 含區外帳面額但它們從未進 alive，
		# 相減會把「未探明的區外怪」全算成已殺（實測 33/33 假邊界）
		"monsters_killed": gm.call("_slain_total"),
		"monsters_total": gm.monsters_total,
		"player_hp": 0.0,
		"player_mana": 0.0,
		# iter-35 多區化：記錄玩家所在區（讀檔回到該區入口）。
		# 空字串＝呼叫端無 WorldDirector（舊測試局），讀檔預設 arena
		"region": region_id,
		# iter-37 任務帳：階段＋進度（QuestSystem snapshot），NPC 解鎖名冊
		# （任務已解鎖的 id，正向日誌）。呼叫端無 QuestSystem（舊測試局）時不寫欄
		"quests": _quests_snapshot(),
		"npcs_unlocked": _npcs_unlocked(),
		# iter-39：背包／金幣（缺欄＝舊檔，讀端維持開局態）
		"inventory": _gear_snapshot(),
		# iter-41：等級／經驗／技能點（缺欄＝舊檔，讀端維持開局態）
		"progress": _progress_snapshot(),
	}
	if player != null and is_instance_valid(player):
		data["player_hp"] = player.hp
		data["player_mana"] = player.mana
	var f := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
	if f == null:
		push_warning("SaveSystem: 無法寫入 %s (%s)" % [SAVE_PATH, error_string(FileAccess.get_open_error())])
		return false
	f.store_string(JSON.stringify(data, "  "))
	f.close()
	return true


## 讀檔回傳資料 dict；無檔或損壞回 null。
## iter-37：任務／NPC 名冊是 autoload（--script 模式下不在全域命名空間，
## static 內一律經 SceneTree 取）。缺系統時寫空帳，讀檔端容忍缺欄。
static func _quests_snapshot() -> Dictionary:
	var tree := Engine.get_main_loop() as SceneTree
	var qs := tree.root.get_node_or_null("QuestSystem") if tree != null else null
	if qs == null:
		return {}
	return qs.call("snapshot")


static func _npcs_unlocked() -> Array:
	var tree := Engine.get_main_loop() as SceneTree
	var ns := tree.root.get_node_or_null("NpcRegistry") if tree != null else null
	if ns == null:
		return []
	return ns.call("unlocked_ids")


## iter-39：InventorySystem 快照（autoload 經樹取，同 QuestSystem 慣例）
static func _gear_snapshot() -> Dictionary:
	var tree := Engine.get_main_loop() as SceneTree
	var inv := tree.root.get_node_or_null("InventorySystem") if tree != null else null
	if inv == null:
		return {}
	return inv.call("snapshot")


## iter-41：ProgressSystem 快照（同慣例；缺系統＝不寫帳）
static func _progress_snapshot() -> Dictionary:
	var tree := Engine.get_main_loop() as SceneTree
	var ps := tree.root.get_node_or_null("ProgressSystem") if tree != null else null
	if ps == null:
		return {}
	return ps.call("snapshot")


static func load_game() -> Variant:
	if not has_save():
		return null
	var f := FileAccess.open(SAVE_PATH, FileAccess.READ)
	if f == null:
		return null
	var parsed: Variant = JSON.parse_string(f.get_as_text())
	f.close()
	if typeof(parsed) != TYPE_DICTIONARY:
		push_warning("SaveSystem: 存檔損壞，忽略")
		return null
	if int(parsed.get("version", 0)) != SAVE_VERSION:
		push_warning("SaveSystem: 存檔版本不符，忽略")
		return null
	return parsed


## 讀檔後套用到 GameManager 與主角（怪物/聖物清場重建由呼叫端負責）。
## ★ iter-37：任務／NPC 回填不在這裡——Main 讀檔路徑走
## apply_loaded_progress、不走本函式，回填必須在「重建任何節點之前」完成
## （WorldDirector 佈點要查 NpcRegistry）。由 Main 在進區前直接呼叫
## apply_quest_state(data)。
static func apply_to_game(data: Variant, player: Node, gm: Node) -> void:
	if data == null:
		return
	gm.apply_loaded_progress(
		int(data.get("monsters_total", 0)),
		int(data.get("monsters_killed", 0)),
		int(data.get("relics_collected", 0)))
	if player != null and is_instance_valid(player) and player.has_method("restore_vitals"):
		player.restore_vitals(float(data.get("player_hp", 100.0)), float(data.get("player_mana", 50.0)))


## iter-41：等級／經驗／技能點账本回填（缺欄＝舊檔維持開局態）。
## ★ 必須先於 apply_quest_state：quest 補發的 quest_completed 會觸發
##   ProgressSystem.add_xp → level_changed，掛線的新玩家若在「尚未回填」
##   的账本上套用會把等級沖掉（實測讀檔局 max_hp 回到無等級基準）。
static func apply_progress_state(data: Variant) -> void:
	if data == null:
		return
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null or tree.root == null:
		return
	var psys := tree.root.get_node_or_null("ProgressSystem")
	if psys != null:
		var pv: Variant = data.get("progress", {})
		if pv is Dictionary and not (pv as Dictionary).is_empty():
			psys.call("restore", pv)


## iter-37：任務階段＋NPC 解鎖回填（缺欄＝舊檔，維持開局態）。
## QuestSystem/NpcRegistry 是 autoload——--script 模式不在命名空間，
## 一律經樹取（SaveSystem 是靜態工具類，借 SceneTree.root）。
static func apply_quest_state(data: Variant) -> void:
	if data == null:
		return
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null or tree.root == null:
		return
	var inv := tree.root.get_node_or_null("InventorySystem")
	if inv != null:
		# iter-39：背包回填已移到 InventorySystem._ready——autoload 啟動就從
		# 磁碟存檔回填，必早於任何玩家 _enter_hook（基準守門依賴此刻
		# equipment_hook_count()==0）。這裡不再重複 restore：data 只是本次
		# 讀檔快照，同局中途覆寫運行態背包反而是錯的（掉過的新裝備會被吞）。
		pass
	var qs := tree.root.get_node_or_null("QuestSystem")
	if qs != null:
		var qv: Variant = data.get("quests", {})
		if qv is Dictionary and not (qv as Dictionary).is_empty():
			qs.call("restore_all", qv)
	var ns := tree.root.get_node_or_null("NpcRegistry")
	if ns != null:
		var nv: Variant = data.get("npcs_unlocked", [])
		if nv is Array:
			ns.call("apply_unlocked", nv)
	# iter-41：等級／經驗回填（缺欄＝舊檔維持開局態）。必須在任何玩家
	# _enter_hook 之前（同 QuestSystem 回填時機契約）。
	var psys := tree.root.get_node_or_null("ProgressSystem")
	if psys != null:
		var pv: Variant = data.get("progress", {})
		if pv is Dictionary and not (pv as Dictionary).is_empty():
			psys.call("restore", pv)
