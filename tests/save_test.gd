extends SceneTree
## 存檔／讀檔 roundtrip 測試（headless）：
## 存檔 → 重開 Main（帶 load_pending）→ 檢查怪物數與聖物數按存檔扣減、HP 回復。

var _frames := 0
var _phase := 0
var _main: Node = null
var _saved_kills := 0


func _initialize() -> void:
	# 清掉舊檔避免干擾
	var d := DirAccess.open("user://")
	if d != null and d.file_exists("save1.json"):
		d.remove("save1.json")
	_start_main(false)


func _start_main(with_load: bool) -> void:
	var ps: PackedScene = load("res://scenes/main/Main.tscn")
	if ps == null:
		print("SAVETEST FAIL: cannot load Main.tscn")
		quit(1)
		return
	if with_load:
		var gmn := root.get_node_or_null("GameManager")
		if gmn != null:
			gmn.set_meta("load_pending", true)
	_main = ps.instantiate()
	root.add_child(_main)


func _process(_delta: float) -> bool:
	_frames += 1
	# --script 模式下 autoload 不在全域命名空間，手動抓（結算畫面會 pause 樹，
	# 本測試手動控制，強制不暫停）
	var gm: Node = root.get_node_or_null("GameManager")
	if gm == null:
		return false
	if _phase == 0 and _frames == 60:
		# 模擬戰況：殺 2 隻怪、拾 1 顆聖物（走真實拾取路徑：先摘群組再報帳），然後存檔
		var mons := get_nodes_in_group("hostile_monster")
		if mons.size() < 6:
			return false
		for i in 2:
			gm.on_monster_died(mons[i])
		var relic_list := get_nodes_in_group("relic")
		if relic_list.is_empty():
			return false
		(relic_list[0] as Node).remove_from_group("relic")
		gm.on_relic_collected("Relic")
		_saved_kills = 2
		var player := _main.get_node_or_null("Player")
		player.hp = 55.0
		if not SaveSystem.save_game(player, gm):
			print("SAVETEST FAIL: save_game returned false")
			quit(1)
			return true
		# 拆掉場景，模拟回主選單再「繼續遊戲」
		gm.set_meta("load_pending", true)
		gm.set_paused(false)
		gm.clear_world_entities()
		_main.queue_free()
		_phase = 1
		_frames = 0
	if _phase == 1 and _frames == 15:
		_start_main(true)
		_phase = 2
		_frames = 0
	if _phase == 2 and _frames == 70:
		var monsters := get_nodes_in_group("hostile_monster").size()
		var relics := get_nodes_in_group("relic").size()
		var player := _main.get_node_or_null("Player")
		var ok := true
		print("SAVETEST monsters_alive=", monsters, " (expect 4)",
			" relics=", relics, " (expect 2)",
			" hp=", player.hp if player else -1, " (expect 55)",
			" total=", gm.monsters_total, " (expect 6)")
		if monsters != 4:
			ok = false
		if relics != 2:
			ok = false
		if player == null or absf(player.hp - 55.0) > 0.01:
			ok = false
		if gm.monsters_total != 6 or gm.monsters_alive != 4:
			ok = false
			print("  alive=", gm.monsters_alive)
		print("SAVETEST ", "PASS" if ok else "FAIL")
		quit(0 if ok else 1)
		return true
	return false
