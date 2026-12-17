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
static func apply_to_game(data: Variant, player: Node, gm: Node) -> void:
	if data == null:
		return
	gm.apply_loaded_progress(
		int(data.get("monsters_total", 0)),
		int(data.get("monsters_killed", 0)),
		int(data.get("relics_collected", 0)))
	if player != null and is_instance_valid(player) and player.has_method("restore_vitals"):
		player.restore_vitals(float(data.get("player_hp", 100.0)), float(data.get("player_mana", 50.0)))
