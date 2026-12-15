extends Node
## iter-24 BOSS 低血狂暴驗證（以場景子節點執行，由 tests/enrage_probe.gd 啟動，
## 同 roar_test 範式——條件達成才過相，固定幀數只設寬容上限）：
## 1. 注入 summon_scene 後召喚到帳本滿（summon_cap）
## 2. 帳本滿時 _begin_summon 被上限擋下（pending 恆空＝不追加召喚體）
## 3. 打到 HP < 40% → _enraged 錨定、冷卻縮短（×0.6）、怒吼環出現。
##    狂暴檢查在 AI 的 update 路徑，所以先切回 Main 狀態再補跑一次
##    _check_enrage（不等下一物理幀；headless 物理幀慢且受擊切 Hit 會繞過）
## 4. 一次性錨定：再打一下仍 _enraged、環不增（無二次怒吼）

var _frames := 0
var _phase := 0
var _boss_ref: Node = null
var _st_ref: Node = null
var _atk_cd0 := 0.0
var _sum_int0 := 0.0
var _cap := 7
var _running := false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS


func _fail(msg: String) -> void:
	print("ENRAGETEST FAIL: ", msg)
	get_tree().quit(1)


func _physics_process(_delta: float) -> void:
	_frames += 1
	if _running:
		return
	match _phase:
		0:
			# 等 Main 場景 BOSS 就緒（只認父節點是 Main 的：主選單背景自帶 World 不算）
			if _boss_ref != null and is_instance_valid(_boss_ref):
				_phase = 1
				return
			for b in get_tree().get_nodes_in_group("boss_warlord"):
				if b != null and is_instance_valid(b) and b.get_parent().name == "Main":
					_boss_ref = b
					_st_ref = b.get_node_or_null("StateMachine/Main")
					break
			if _boss_ref == null or _st_ref == null:
				if _frames > 900:
					_fail("boss/state missing (boss=%s)" % _boss_ref)
			elif _frames > 240:
				_fail("boss not ready in time")
		1:
			# 注入召喚場景並召喚到帳本滿（上限防刷屏的前提是「能召到滿」）。
			# 生成有 2 幀閘門（iter-16），先等 _spawned 否則 alive 恆 0 空轉 10 次
			if not (get_tree().current_scene.get_node("SpawnSystem").get("_spawned")):
				if _frames > 600:
					_fail("spawn never armed")
				return
			var ws := load("res://scenes/characters/monsters/SkeletonWarrior.tscn")
			if ws == null:
				_fail("warrior scene missing")
				return
			_st_ref.set("summon_scene", ws)
			_atk_cd0 = float(_st_ref.get("boss_attack_cooldown"))
			_sum_int0 = float(_st_ref.get("summon_interval"))
			_cap = int(_st_ref.get("summon_cap"))
			var guard := 0
			while int(GameManager.monsters_alive) < _cap and guard < 10:
				# 未狂暴：上限不生效，正常召喚填帳本（正式每 12 秒一輪的快進版）
				guard += 1
				_st_ref.call("_begin_summon", _boss_ref)
				_st_ref.call("_release_summons", _boss_ref)
			if int(GameManager.monsters_alive) < _cap:
				_fail("cannot fill to cap (alive=%d cap=%d)" % [
					int(GameManager.monsters_alive), _cap])
				return
			# 狂暴＋帳本滿＝上限生效（同正式「激戰中跌破閾值後继续召」的場景）。
			# 不在此設 _roar_done：phase 3 要驗正式觸發路徑自己怒吼
			_st_ref.set("_enraged", true)
			_phase = 2
		2:
			# 帳本滿：_begin_summon 必須被擋下（pending 恆空＝沒排進召喚體）
			_st_ref.call("_begin_summon", _boss_ref)
			var pending: Array = _st_ref.get("_summon_pending")
			if pending.size() != 0:
				_fail("summon not capped (pending=%d alive=%d)" % [
					pending.size(), int(GameManager.monsters_alive)])
				return
			_running = true
			_phase = 3
			_run_enrage()
		4:
			# 一次性錨定：再打一下（仍存活、仍在閾值下）不再第二次怒吼
			if _frames < 30:
				return
			var rings_before := get_tree().get_nodes_in_group("roar_ring").size()
			_boss_ref.call("take_damage", 10.0, null)
			if not (_st_ref.get("_enraged")):
				_fail("enrage flag lost")
				return
			var rings_after := get_tree().get_nodes_in_group("roar_ring").size()
			if rings_after > rings_before:
				_fail("double roar on re-hit (rings %d -> %d)" % [
					rings_before, rings_after])
				return
			print("ENRAGETEST PASS (cap=%d alive=%d cd %.2f->%.2f si %.1f->%.1f)" % [
				_cap, int(GameManager.monsters_alive), _atk_cd0,
				float(_st_ref.get("boss_attack_cooldown")), _sum_int0,
				float(_st_ref.get("summon_interval"))])
			get_tree().quit(0)


func _run_enrage() -> void:
	# 等一幀讓 AI update 自然跑過（驗證未跌破時不提前狂暴）。
	# 先清 phase 1 為帳本設的模擬狂暴——正式路徑要在下面自己豎旗
	_st_ref.set("_enraged", false)
	await get_tree().physics_frame
	if (_st_ref.get("_enraged")):
		_fail("eager enrage at hp=%f" % float(_boss_ref.get("hp")))
		return
	var hp_max := float(_boss_ref.get("stats").max_hp)
	var needed := float(_boss_ref.get("hp")) - hp_max * 0.39
	_boss_ref.call("take_damage", needed, null)
	# take_damage 會切 Hit 狀態（0.35s）繞過 Main.update——直接切回 Main
	# （enter 只重置計時與巡邏點，不重置 _enraged/_roar_done，合法），
	# 再手動補跑一次狂暴檢查，模擬「下一幀 AI 看到低血」的同步版
	_st_ref.get("char").get_node("StateMachine").call("transition", &"Main")
	_st_ref.call("_check_enrage", _boss_ref)
	if not (_st_ref.get("_enraged")):
		_fail("not enraged at hp=%f frac=%.3f" % [
			float(_boss_ref.get("hp")), float(_boss_ref.get("hp")) / hp_max])
		return
	var cd := float(_st_ref.get("boss_attack_cooldown"))
	var si := float(_st_ref.get("summon_interval"))
	if not (cd < _atk_cd0 and absf(cd - _atk_cd0 * 0.6) < 0.01):
		_fail("atk cooldown not shortened: %f -> %f" % [_atk_cd0, cd])
		return
	if not (si < _sum_int0 and absf(si - _sum_int0 * 0.6) < 0.01):
		_fail("summon interval not shortened: %f -> %f" % [_sum_int0, si])
		return
	if not (_st_ref.get("_roar_done")):
		_fail("enrage roar not fired")
		return
	# RingFx 第二環是 0.35s 延迟生成——等真實時間 0.6s 再數（headless 幀慢）
	var t0 := Time.get_ticks_msec()
	while get_tree().get_nodes_in_group("roar_ring").size() < 2 \
			and Time.get_ticks_msec() - t0 < 1500:
		await get_tree().process_frame
	if get_tree().get_nodes_in_group("roar_ring").size() < 2:
		_fail("enrage roar rings missing: %d" % [
			get_tree().get_nodes_in_group("roar_ring").size()])
		return
	_phase = 4
	_frames = 0
	_running = false
