extends SceneTree
## iter-21 分批出場探針（headless）：
## 1. spawn 落地後 total==7 恆定，但場上只有首批 4 隻
## 2. 佇列怪在 WaveQueue 容器內：不在 hostile_monster 群組、
##    process_mode=DISABLED（物理凍結）
## 3. 殺到 fighting<=threshold 且過冷卻 → 自動放行：回群組、INHERIT、
##    脫離容器
## 4. 結算（LOST/WON）期間不放行
## 範式：--script 模式下用 SceneTree 直接 add_child Main（同 boss_test）

var _frames := 0
var _phase := 0
var _ok := true
var _log := ""
var _main: Node = null


func _initialize() -> void:
	# 立即掛入（同 boss_test）：headless 無 vsync，Timer(0.001) 在掛入
	# 當幀就到期、spawn_all 同步跑完——延後掛入反而会让生成在掛入前
	# 就由兜底路徑完成（實測第 3 幀時場上已 7）。掛入當幀 phase 0
	# 開始輪詢，total==7 即為 spawn_all 落地那一刻
	pass


func _add_main() -> void:
	var ps: PackedScene = load("res://scenes/main/Main.tscn")
	if ps == null:
		print("WAVETST FAIL: cannot load Main.tscn")
		quit(1)
		return
	_main = ps.instantiate()
	root.add_child(_main)


func _gm() -> Node:
	return root.get_node_or_null("GameManager")


func _ss() -> Node:
	var sc := current_scene if current_scene != null else _main
	return sc.get_node_or_null("SpawnSystem") if sc != null else null


## 區外帳面額（iter-35 多區化）：程序化區 .tres 彙算，與 SpawnSystem 同來源
func _calc_off_expect() -> int:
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


func _fail(msg: String) -> void:
	if not _ok:
		return
	_ok = false
	print("WAVETST FAIL: " + msg)


func _is_monster_root(m: Node) -> bool:
	var scr: Script = m.get_script()
	return scr != null and String(scr.resource_path).ends_with("MonsterAI.gd")


func _is_wave_queued(m: Node) -> bool:
	var pa := m.get_parent()
	while pa != null:
		if String(pa.get_name()) == "WaveQueue" or bool(pa.get_meta("wave_queue", false)):
			return true
		pa = pa.get_parent()
	return false


func _mons_on_field() -> int:
	var n := 0
	for m in get_nodes_in_group("hostile_monster"):
		if m != null and is_instance_valid(m) and _is_monster_root(m) and not _is_wave_queued(m):
			if m.get("hp") == null or float(m.get("hp")) > 0.0:
				n += 1
	return n


func _finish() -> void:
	print("WAVETST ", "PASS" if _ok else "FAIL", " (", _log, ")")
	quit(0 if _ok else 1)


func _process(_delta: float) -> bool:
	_frames += 1
	if _main == null:
		_add_main()
		# ★ 4.8 實測雷：--script 模式手動 add_child 的場景不會成為
		# current_scene（只有 change_scene_to_file 會設定）。原寫法依賴
		# current_scene 找 SpawnSystem → autoload 一存在就永遠找不到，
		# 在 600 幀閘誤報 "gm/spawnsystem missing"。直接用 _main。
	var gm := _gm()
	var ss := _main.get_node_or_null("SpawnSystem") if _main != null else null
	if _frames > 2500:
		_fail("wall timeout phase=" + str(_phase))
		_finish()
		return true
	if gm == null or ss == null:
		if _frames > 600:
			_fail("gm/spawnsystem missing")
			_finish()
			return true
		return false

	match _phase:
		0:
			# 等首批落地：total 齊 7、場上 4（佇列 3）
			if int(gm.get("monsters_total")) < 7:
				if _frames > 1500:
					_fail("total 未到 7（=" + str(gm.get("monsters_total")) + "）")
					_finish()
				return false
			var on_field := _mons_on_field()
			if on_field >= 7:
				_fail("全部直接上場（場上 " + str(on_field) + "）")
				_finish()
				return true
			if on_field < 4:
				# 首批還沒全部 ready（ModelHost 掛模型的協程推遲進樹）
				if _frames > 1500:
					_fail("首批只有 " + str(on_field) + " 隻")
					_finish()
				return false
			# 佇列檢查
			var q: Array = ss.get("_backlog")
			if q.size() != 2:
				_fail("佇列=" + str(q.size()) + " expect 2")
				_finish()
				return true
			var h: Node = q[0]
			var mon := h.get_child(0)
			if mon.is_in_group("hostile_monster"):
				_fail("佇列怪竟在 hostile_monster 群組")
			if int(mon.get("process_mode")) != Node.PROCESS_MODE_DISABLED:
				_fail("佇列怪未凍結 process_mode=" + str(mon.get("process_mode")))
			_log += "field4+queue2 "
			_phase = 1
			_frames = 0
		1:
			# 殺到場上剩 2（首批 4 隻裡殺 2 隻）→ fighting=alive-3
			# 初始 alive=7、fighting=4；殺 2 → alive=5、fighting=2 ≤ 2
			if _frames == 30:
				var mons := get_nodes_in_group("hostile_monster")
				var killed := 0
				for m in mons:
					if killed >= 2:
						break
					if bool(m.get("is_boss")):
						continue
					if m.get("hp") != null and float(m.get("hp")) > 0.0:
						m.call("take_damage", 99999.0, null)
						killed += 1
				if killed < 2:
					_fail("殺不满 2 隻")
					_finish()
					return true
			if _frames < 40:
				return false
			# 輪詢放行（状态輪詢不用固定幀）：放行要等死亡怪完全移出群組
			# （hp≤0 過濾）＋wave_refill_frames 冷卻，實際落地幀會漂移
			if _mons_on_field() == 3:
				# ★ iter-35 多區化：正常局 total 含區外帳（程序化區 13）。
				# 區外殲滅帳由玩家（auto-battle）隨時在打，total 是「只增
				# 不減」的帳——判據改「≥ 進場額 7＋區外帳面額」且與 phase 0
				# 基數一致（放行本身不改 total）
				if int(gm.get("monsters_total")) < 7 + _calc_off_expect():
					_fail("放行後 total 縮了=" + str(gm.get("monsters_total")))
				_log += "refill->3 "
				_phase = 2
				_frames = 0
				return false
			if _mons_on_field() > 3:
				_fail("放行過度：場上=" + str(_mons_on_field()) + " expect 3")
				_finish()
				return true
			if _frames > 900:
				_fail("冷卻後始終未放行：場上=" + str(_mons_on_field()) + " expect 3")
				_finish()
				return true
			return false
		2:
			# 結算中不放行：殺玩家 → LOST，佇列还剩 2，等 400 幀
			# （遠超冷卻）場上不得變多
			if _frames == 5:
				var pl := get_first_node_in_group("player")
				if pl == null:
					_fail("player missing")
					_finish()
					return true
				pl.call("take_damage", 99999.0, null)
			if _frames < 10:
				return false
			if int(gm.get("state")) != 5:  # LOST
				if _frames < 900:
					return false
				_fail("未進 LOST state=" + str(gm.get("state")))
				_finish()
				return true
			var field_at_lost := _mons_on_field()
			_phase = 3
			_frames = 0
			_log += "lost_field" + str(field_at_lost) + " "
			_seed_lost_field = field_at_lost
		3:
			if _frames < 400:
				return false
			if _mons_on_field() != _seed_lost_field:
				_fail("結算中放行了！" + str(_seed_lost_field) + " -> " + str(_mons_on_field()))
				_finish()
				return true
			_log += "no-refill-in-lost "
			_finish()
			return true
	return false


var _seed_lost_field := 0
