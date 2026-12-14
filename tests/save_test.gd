extends SceneTree
## 存檔／讀檔 roundtrip 測試（headless）：
## 存檔 → 重建 Main（帶 load_pending）→ 檢查怪物數與聖物數按存檔扣減、HP 回復。
## 注意：--script 模式（headless）下沒有真实音訊輸出裝置，播放器不會建立
## 播放實例；退出時把全部 stream 擰掉即可避免 WAV／ObjectDB 洩漏報告
## （實測 stop／free 都清不掉，是 headless 播放核心的已知行為）。

var _frames := 0
var _phase := 0
var _main: Node = null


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
		var player := _main.get_node_or_null("Player")
		player.hp = 55.0
		if not SaveSystem.save_game(player, gm):
			print("SAVETEST FAIL: save_game returned false")
			quit(1)
			return true
		# 拆掉場景，模拟回主選單再「繼續遊戲」。整個 Main 同步 free，怪物／聖物
		# 隨之釋放；Bgm 也一起拆掉（只清群組會讓殘留 Bgm 觸發 _start_bgm
		# early-return，重建場景後無 BGM）
		gm.set_meta("load_pending", true)
		gm.set_paused(false)
		root.remove_child(_main)
		_main.free()
		_main = null
		_phase = 1
		_frames = 0
	if _phase == 1 and _frames == 15:
		# 過渡期（Main 已清、新的未建）：補發一次計數訊號，讓 HUD 顯示
		# 「0/6」而非上一局殘留的 4/6（重建後 SpawnSystem 會重新累加回正）
		gm.monsters_alive = 0
		gm.monster_count_changed.emit(0, 0)
		_start_main(true)
		if _main == null:
			print("SAVETEST FAIL: restart failed")
			quit(1)
			return true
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
		# 退出前讓 Main 自己收尾 BGM（stop＋擰 stream＋移除節點），再把整棵樹
		# 殘留的 stream 擰掉。headless 下 play() 過的 WAV 必然報 ObjectDB 洩漏
		# （Godot 4.8 無播放裝置的已知行為），以 SAVETEST PASS 為準
		if is_instance_valid(_main) and _main.has_method("_shutdown_bgm"):
			_main.call("_shutdown_bgm")
		_clear_all_streams(root)
		await process_frame
		quit(0 if ok else 1)
		return true
	return false


## 退出前把整棵樹上的音訊 stream 全部擰掉（含 queue_free 掛起中的節點），
## 讓 WAV 資源引用降到最低
func _clear_all_streams(n: Node) -> void:
	if n is AudioStreamPlayer:
		(n as AudioStreamPlayer).stream = null
	if n is AudioStreamPlayer3D:
		(n as AudioStreamPlayer3D).stream = null
	for c in n.get_children():
		_clear_all_streams(c)
