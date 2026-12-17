extends SceneTree
## BOSS（亡靈將領）專項驗證（headless）：
## 1. BOSS 生成且進入 boss_warlord 群組、血量為 BoneWarlord.tres 的 220
## 2. 普通怪 6 隻 + BOSS 1 隻 = hostile_monster 7
## 3. 召喚：把 summon_scene 注入後觸發 _summon()，hostile_monster 增 2、
##    GameManager.monsters_total 同步 +2（走正式 register 路）
## 4. 旋擊排程 schedule_melee_sweep(…,3.0,PI) 不崩潰（多發陣列路徑）

var _frames := 0
var _main: Node = null
var _phase := 0
## 區外帳面額（iter-35 多區化）：程序化區 .tres 彙算，與 SpawnSystem 同來源
var _off_expect := 0


## 從 resources/regions/*.tres 現算非 arena 區的佈防總數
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


func _initialize() -> void:
	# ★ iter-35 多區化：Main.tscn 現含 WorldDirector，正常局灌區外帳
	# （程序化區總額 13）——total 契約改從 .tres 現算（與 SpawnSystem 同來源）
	_off_expect = _calc_off_expect()
	var ps: PackedScene = load("res://scenes/main/Main.tscn")
	if ps == null:
		print("BOSSTEST FAIL: cannot load Main.tscn")
		quit(1)
		return
	_main = ps.instantiate()
	root.add_child(_main)


var _boss_ref: Node = null


func _boss() -> Node:
	for m in get_nodes_in_group("boss_warlord"):
		if is_instance_valid(m):
			return m
	return null


func _process(_delta: float) -> bool:
	_frames += 1
	var gm: Node = root.get_node_or_null("GameManager")
	if gm == null:
		return false
	if _phase == 0 and _frames == 60:
		var ok := true
		var b := _boss()
		if b == null:
			print("BOSSTEST FAIL: no boss_warlord in scene")
			_finish(gm, false)
			return true
		if absf(float(b.hp) - 220.0) > 0.01:
			print("BOSSTEST FAIL: boss hp=", b.hp, " expect 220")
			ok = false
		var mons := get_nodes_in_group("hostile_monster").size()
		if mons != 5:
			print("BOSSTEST FAIL: hostile_monster=", mons, " expect 5")
			ok = false
		if gm.monsters_total != 7 + _off_expect:
			print("BOSSTEST FAIL: monsters_total=", gm.monsters_total, " expect ", 7 + _off_expect)
			ok = false
		# 召喚：注入場景（正式路由 SpawnSystem 做，這裡補上）並直接觸發
		var st: Node = b.get_node_or_null("StateMachine/Main")
		var ws := load("res://scenes/characters/monsters/SkeletonWarrior.tscn")
		if st == null or ws == null:
			print("BOSSTEST FAIL: state or warrior scene missing")
			_finish(gm, false)
			return true
		st.set("summon_scene", ws)
		st.call("_summon", b)
		_boss_ref = b
		_phase = 1
		_frames = 0
		_summon_ok = ok
	if _phase == 1 and _frames == 5:
		var b := _boss_ref
		var ok2: bool = _summon_ok
		var mons := get_nodes_in_group("hostile_monster").size()
		if mons != 7:
			print("BOSSTEST FAIL: after summon hostile_monster=", mons, " expect 7")
			ok2 = false
		if gm.monsters_total != 9 + _off_expect:
			print("BOSSTEST FAIL: after summon total=", gm.monsters_total, " expect ", 9 + _off_expect)
			ok2 = false
		# 旋擊多發排程（大範圍 360 度）不崩潰；打一发 BOSS 也不崩
		b.call("schedule_melee_sweep", 0.05, 20.0, 3.0, PI)
		b.call("take_damage", 30.0, null)
		_phase = 2
		_frames = 0
		_final_ok = ok2
	if _phase == 2 and _frames == 20:
		var bb := _boss()
		if bb == null:
			print("BOSSTEST FAIL: boss gone after sweep")
			_final_ok = false
		print("BOSSTEST ", "PASS" if _final_ok else "FAIL",
			" (boss_hp=", bb.hp if bb else -1, ", total=", gm.monsters_total, ")")
		_finish(gm, _final_ok)
	return false


var _summon_ok := true
var _final_ok := true


func _finish(gm: Node, ok: bool) -> void:
	if is_instance_valid(_main) and _main.has_method("_shutdown_bgm"):
		_main.call("_shutdown_bgm")
	_clear_all_streams(root)
	await process_frame
	quit(0 if ok else 1)


func _clear_all_streams(n: Node) -> void:
	if n is AudioStreamPlayer or n is AudioStreamPlayer3D:
		n.stream = null
	for c in n.get_children():
		_clear_all_streams(c)
