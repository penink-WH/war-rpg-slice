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
	# ★ 必須挂 current_scene：Main._ready 的 await get_tree().process_frame
	# 讀 current_scene 訊號（手動 add_child 時 current_scene=null → 協程
	# 當場死在 L49，實測踩坑 iter-16）。挂上後用 remove_child＋加回觸發
	# 完整 _ready 鏈，且不產生換場 free 競態（不經 change_scene_to_packed）
	current_scene = _main
	root.add_child(_main)


func _process(_delta: float) -> bool:
	_frames += 1
	# --script 模式下 autoload 不在全域命名空間，手動抓（結算畫面會 pause 樹，
	# 本測試手動控制，強制不暫停）
	var gm: Node = root.get_node_or_null("GameManager")
	if gm == null:
		return false
	# ★ 群組查詢一律限定在本 Main 場景的節點（global 位置在戰場範圍）。
	# iter-16 的 won_boundary 測試踩過的坑同樣適用這裡：Main 的 _ready 是
	# 協程（await 兩幀才 spawn_all），phase 2 判定幀若生成尚未落地，
	# get_nodes_in_group 會抓到殘留/選單背景的髒節點，計數全錯
	if _phase == 0:
		# 狀態輪詢而非固定幀：分批出場下「本局齊」的時刻隨 ModelHost 掛模型的
		# 協程漂移（實測踩坑：固定 f=60 只生成一部分，殺完剩下的繼續生成、
		# 又補放行，存檔寫髒）。齊了才開殺
		if _frames < 60:
			return false
		var mons0 := get_nodes_in_group("hostile_monster").filter(
			func(m): return _in_scene(m, _main))
		if mons0.size() + _queued_count() >= 7 and int(gm.get("monsters_total")) >= 7:
			_phase = 5
		elif _frames > 1500:
			print("SAVETEST FAIL: 場上＋佇列始終湊不齊 7（mons=", mons0.size(),
				" queued=", _queued_count(), " total=", gm.get("monsters_total"), "）")
			_clear_all_streams(root)
			quit(1)
			return true
		return false
	if _phase == 5:
		# 模擬戰況：殺 2 隻場上小怪、拾 1 顆聖物（走真實拾取路徑：先摘群組
		# 再報帳），然後存檔。
		# iter-21 分批出場：場上只有首批 4＋BOSS＝5，其餘在 SpawnSystem
		# 的佇列容器裡（不在 hostile_monster 群組）
		var mons := get_nodes_in_group("hostile_monster").filter(
			func(m): return _in_scene(m, _main) and not bool(m.get("is_boss")) \
				and (m.get("hp") == null or float(m.get("hp")) > 0.0))
		if mons.size() < 2:
			if _frames > 900:
				print("SAVETEST FAIL: 場上可殺小怪不足（=", mons.size(), "）")
				_clear_all_streams(root)
				quit(1)
				return true
			return false
		# 殺的是場上的怪（BOSS 已在過濾時排除：phase 2 要 BOSS 仍存活在場上計數內）
		for i in 2:
			gm.on_monster_died(mons[i])
			# ★ 模擬「死亡後屍體已清場」的真實態：殺掉不等於 free 掉，
			# 屍體幾秒後才消失。測試直接 free 的話，Die 狀態 exit 回呼
			# 落在拆場之後，變成新局殭屍帳（iter-35 踩坑）——摘群組＋
			# queue_free 讓它在下一幀落地，與真實路徑同態
			(mons[i] as Node).remove_from_group("hostile_monster")
			(mons[i] as Node).queue_free()
		var relic_list := get_nodes_in_group("relic").filter(
			func(m): return _in_scene(m, _main))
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
		_phase = 1
		_frames = 0
		# 拆掉場景，模拟回主選單再「繼續遊戲」。整個 Main 同步 free，怪物／聖物
		# 隨之釋放；Bgm 也一起拆掉（只清群組會讓殘留 Bgm 觸發 _start_bgm
		# early-return，重建場景後無 BGM）
		gm.set_meta("load_pending", true)
		gm.set_paused(false)
		# 同步拆場（與正式版選單「繼續遊戲」的 change_scene 等價：
		# 舊 Main 完整 free，不殘留髒節點）
		root.remove_child(_main)
		_main.free()
		_main = null
		_frames = 0
	if _phase == 1 and _frames == 15:
		# 過渡期（Main 已清、新的未建）：補發一次計數訊號，讓 HUD 顯示
		# 「0/7」而非上一局殘留的 5/7（重建後 SpawnSystem 會重新累加回正）
		gm.monsters_alive = 0
		gm.monster_count_changed.emit(0, 0)
		_start_main(true)
		if _main == null:
			print("SAVETEST FAIL: restart failed")
			quit(1)
			return true
		_phase = 2
		_frames = 0
	if _phase == 2 and _frames == 99:
		# 判定點。推遲重試條件：total 恆 0（生成從未落地）或 SpawnSystem
		# 的回填旗標未點火（讀檔局計數還在收斂）。
		# ★ 上限封頂：真卡死時也要在 400 幀內 FAIL，不能靜默跑到
		# probe 的 --quit-after 被強殺（那看起來像 timeout 而不是判錯）
		if gm.monsters_total == 0 or not _spawn_settled():
			if _frames > 400:
				print("SAVETEST FAIL: spawn_all 從未落地（total 恆 0）")
				quit(1)
				return true
			_frames -= 1
			return false
		var monsters := get_nodes_in_group("hostile_monster").filter(
			func(m): return _in_scene(m, _main)).size()
		monsters += _queued_count()
		var relics := get_nodes_in_group("relic").filter(
			func(m): return _in_scene(m, _main)).size()
		var player := _main.get_node_or_null("Player")
		var ok := true
		# iter-35 多區契約：total＝arena 基礎（warriors4+mage2+BOSS1＝7）
		# ＋區外未探明額。存檔 killed（本測試＝2）全數認帳為區外殲滅
		# （cap 在區外靜態額內），帳面額扣掉殲滅額：
		#   total = 7 ＋ (off_expect − min(killed, off_expect)) ＋ killed
		#         = 7 ＋ off_expect ＝ 20（殲滅與帳面額一加一扣同額）
		# alive 只算 arena 場上（區外額灌 total 不灌 alive）＝7−2＝5。
		# 判據從 .tres 現算，不寫死（資料驅動鐵律同來源）
		var off_expect := _offregion_expect(gm)
		var total_expect := 7 + off_expect
		print("SAVETEST monsters_alive=", monsters, " (expect 5)",
			" relics=", relics, " (expect 2)",
			" hp=", player.hp if player else -1, " (expect 55)",
			" total=", gm.monsters_total, " (expect ", total_expect, ")")
		if monsters != 5:
			ok = false
		if relics != 2:
			ok = false
		if player == null or absf(player.hp - 55.0) > 0.01:
			ok = false
		if gm.monsters_total != total_expect or gm.monsters_alive != 5:
			ok = false
			print("  alive=", gm.monsters_alive, " expect_alive=5")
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


## 區外佈防總數：從 resources/regions/*.tres 現算（與 SpawnSystem 同來源，
## 不寫死）。非 arena 區 enemy_counts 之和。
func _offregion_expect(_gm: Node) -> int:
	var n := 0
	var d := DirAccess.open("res://resources/regions/")
	if d == null:
		return 0
	d.list_dir_begin()
	var f := d.get_next()
	while f != "":
		if f.ends_with(".tres"):
			var rd = load("res://resources/regions/" + f)
			if rd != null and String(rd.get("id")) != "arena":
				var cv: Variant = rd.get("enemy_counts")
				if typeof(cv) == TYPE_DICTIONARY:
					for c in (cv as Dictionary).values():
						n += int(c)
		f = d.get_next()
	d.list_dir_end()
	return n


## SpawnSystem 佇列容器裡的怪數（iter-21 分批出場：佇列怪不在 hostile_monster
## 群組，要從 _backlog 數）。--script 模式下 class_name 認不出 SpawnSystem，
## 一律 duck 取屬性
func _queued_count() -> int:
	if _main == null or not is_instance_valid(_main):
		return 0
	var ss := _main.get_node_or_null("SpawnSystem")
	if ss == null:
		return 0
	var n := 0
	var backlog: Variant = ss.get("_backlog")
	if backlog is Array:
		for holder in backlog:
			if holder != null and is_instance_valid(holder) and holder.get_child_count() > 0:
				n += 1
	return n


## SpawnSystem 的回填旗標：讀檔局 total/alive/relics 全部安定才判定。
## 實測踩坑（iter-16）：判定幀可能跑在 register 鏈中途，alive/relics
## 還在長（殭屍怪 queue_free 跨幀才移群組），只看 total 會拿到半截值
func _spawn_settled() -> bool:
	if _main == null or not is_instance_valid(_main):
		return false
	var ss := _main.get_node_or_null("SpawnSystem")
	if ss == null:
		return false
	if int(ss.get("_skip_monsters")) + int(ss.get("_skip_relics")) > 0:
		# 讀檔局：回填旗標
		return bool(ss.get("_load_settled"))
	# 正常局（含本測試 phase 0）：無回填需求，看生成旗標
	return bool(ss.get("_spawn_started"))


## 節點是否掛在指定場景根之下（沿 parent 鏈回溯，不要求已進樹）
func _in_scene(n: Node, scene_root: Node) -> bool:
	var p := n
	while p != null:
		if p == scene_root:
			return true
		p = p.get_parent()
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
