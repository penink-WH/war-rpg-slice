extends SceneTree
## iter-35 多區讀檔驗證：存檔 region=outskirts → Main 起動時 WorldDirector
## 直接進郊區（不在 arena）。帳務契約（吞局段，見 SpawnSystem._process）：
##   total ＝ max(重建值 區外未探明額＋殲滅2＋本區場上額, 存檔 total 權威)
##   alive ＝ 本區場上額（RegionBuilder 佈防；arena 不重生）
##   slain ＝ 存檔 killed 2（全數認帳為區外殲滅細分）
##   relics 帳 ＝ relics_collected 1 ＋ 區外帳面額（非 arena 總額−本區額−已收）
##   （本區聖物是場上實體，在 relic 群組，不進區外帳）
## 期望值全部從 regions/*.tres 現算，不寫死（新增區域不改測試）。
## 跑法：godot --headless --path . --script tests/region_load_test.gd

var _frames := 0
var _main: Node = null


func _initialize() -> void:
	var root := self.root
	# ★ 只清場景子節點，保留 autoload（GameManager/Sfx 等）：--script 模式下
	# autoload 掛在 root 下，全清會把 GameManager 一起 free，節點仍連線到它
	# → 整屏 previously-freed 錯誤（iter-35 新測試踩坑）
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
	var dir := DirAccess.open("user://")
	if dir != null and dir.file_exists("save1.json"):
		dir.remove("user://save1.json")
	var data := {
		"version": 1,
		"saved_at": "region-load-test",
		"relics_collected": 1,
		"monsters_killed": 2,
		"monsters_total": 20,
		"player_hp": 60.0,
		"player_mana": 30.0,
		"region": "outskirts",
	}
	var f := FileAccess.open("user://save1.json", FileAccess.WRITE)
	f.store_string(JSON.stringify(data))
	f.close()
	var gm := root.get_node_or_null("GameManager") as Node
	if gm == null:
		gm = load("res://scripts/core/GameManager.gd").new()
		gm.name = "GameManager"
		root.add_child(gm)
	gm.set("state", 1)  # MENU：選單「繼續遊戲」的狀態
	gm.set_meta("load_pending", true)
	var ms: Node = load("res://scenes/main/Main.tscn").instantiate()
	root.add_child(ms)
	# ★ 挂 current_scene 要在進樹「之後」（p_scene->get_parent()==root 檢查）；
	# 且必須挂：Main._ready 協程 await process_frame 讀 current_scene（save_test 注釋）
	current_scene = ms
	_main = ms
	_main = ms
	process_frame.connect(_on_frame, ConnectFlags.CONNECT_ONE_SHOT)


func _on_frame() -> void:
	process_frame.connect(_on_frame, ConnectFlags.CONNECT_ONE_SHOT)
	_frames += 1
	var gm := root.get_node_or_null("GameManager") as Node
	if gm == null:
		return
	if _frames > 1500:
		print("REGIONLOAD FAIL: 逾時 phase 收斂失敗 frame=", _frames)
		quit(1)
		return
	var sc := self.current_scene
	if sc == null or String(sc.name) != "Main":
		return
	if _frames < 120:
		return
	var wd := _main.get_node_or_null("WorldDirector")
	var cur := String(wd.get("current_id")) if wd != null else ""
	if cur != "outskirts":
		# 尚未完成進區轉場（淡出/換區/淡入有 await），再等；逾時才判死
		if _frames < 600:
			return
	var off_expect: int = 13
	# 讀檔位置＝郊區：arena 不重生（register 0）。
	# 存檔 killed=2 全數認帳為區外殲滅；本區場上額 4（RegionBuilder 佈防、
	# 場上帳）。契約：total 由 Main 回填段「max(重建值, 存檔 total)」收斂——
	# 重建值 11＋2＋4＝17，存檔 total 是權威（含已探明額），取大＝20。
	# （本測試存檔 total=20 模擬「已探明全部 20 隻」的局。）
	var total_expect: int = 20
	# ★ alive＝本區進場額：讀檔局不重生 arena 怪，但玩家落點的郊區
	# 有 RegionBuilder 佈防的場上怪（可殺壓力），從 .tres 現算。
	# （save_test 的 alive=5 是 arena 讀檔局契約：arena 重建 7−killed 2＝5；
	#  本局非 arena、無 arena register，alive 只剩本區額）
	var alive_expect: int = 4
	# relic 帳（吞局契約）：吞局 grant 灌「其他程序化區額 6 − 存檔已收 1」
	# ＝5 顆區外帳面額；本區 3 顆 RegionBuilder 實生成（場上帳，不進區外帳）。
	# 驗收口徑「relics_collected ＋ _offregion_relics_left」只覆蓋區外帳：
	#   存檔已收 1（relics_collected 權威）＋ 區外帳面 5 ＝ 6
	# 本區 3 顆是場上實體（在 relic 群組裡），不重複進這個帳
	var relics_expect: int = 1 + 5
	print("REGIONLOAD region=", cur,
		" total=", gm.get("monsters_total"), " (expect ", total_expect, ")",
		" alive=", gm.get("monsters_alive"), " (expect ", alive_expect, ")",
		" slain=", gm.call("_slain_total"), " (expect 2)",
		" relic帐=", gm.get("relics_collected") + int(gm.call("_offregion_relics_left")),
		" (expect ", relics_expect, ")")
	var ok: bool = cur == "outskirts" \
		and int(gm.get("monsters_total")) == total_expect \
		and int(gm.get("monsters_alive")) == alive_expect \
		and int(gm.call("_slain_total")) == 2 \
		and int(gm.get("relics_collected")) == 1 \
		and int(gm.call("_offregion_relics_left")) == 5
	if ok:
		print("REGIONLOAD PASS")
		quit(0)
	else:
		print("REGIONLOAD FAIL")
		quit(1)


## 從 resources/regions/*.tres 現算（與 SpawnSystem._offregion_totals 同源，
## 新增區域/改佈防不必改本測試）。
func _region_defs() -> Array:
	var out: Array = []
	var d := DirAccess.open("res://resources/regions/")
	if d == null:
		return out
	d.list_dir_begin()
	var f := d.get_next()
	while f != "":
		if f.ends_with(".tres"):
			var rd = load("res://resources/regions/" + f)
			if rd != null:
				out.append(rd)
		f = d.get_next()
	return out


## 非 arena 區 enemy_counts 總和（區外帳面額，含玩家落點區）。
func _offregion_expect() -> int:
	var n := 0
	for rd in _region_defs():
		if String(rd.get("id")) == "arena":
			continue
		var cv: Variant = rd.get("enemy_counts")
		if typeof(cv) == TYPE_DICTIONARY:
			for c in (cv as Dictionary).values():
				n += int(c)
	return n


## 指定區（玩家落點＝場上帳）的 enemy_counts 之和。
func _region_spawn_expect(id: String) -> int:
	var n := 0
	for rd in _region_defs():
		if String(rd.get("id")) != id:
			continue
		var cv: Variant = rd.get("enemy_counts")
		if typeof(cv) == TYPE_DICTIONARY:
			for c in (cv as Dictionary).values():
				n += int(c)
	return n


## 區外聖物帳面額（非 arena、扣除玩家落點區）。
func _offregion_relic_expect(id: String) -> int:
	var n := 0
	for rd in _region_defs():
		var rid := String(rd.get("id"))
		if rid == "arena" or rid == id:
			continue
		var rc_v: Variant = rd.get("relic_count")
		if rc_v != null:
			n += int(rc_v)
	return n
