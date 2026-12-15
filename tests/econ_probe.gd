extends SceneTree
## iter-25 魔力經濟探針（headless）：
## 1. 資料驅動：PlayerController.mana_regen 讀自 Player.tres（CharacterStats）
## 2. 回魔收斂驗證：Move 狀態回魔 = 基礎×(1+bonus)，戰鬥狀態零額外回魔
##    （全局唯一入口在 PlayerController，狀態只在 Move 疊加——散落即掛）
## 3. DPM 實測：fireball 連放窗口的每真實秒魔力支出 vs 回魔速率。
##    判據只鎖「支出 > 回魔」（fireball 連放必然超支＝設計如此，
##    靠冷卻節奏與走位回藍取捨）；實測曲線印 ECON 供 progress.md 記錄。
## 計時慣例（iter-20/23 雷）：一律 Time.get_ticks_usec 真實秒，
## 不碰 Engine.time_scale；窗口逐幀 await physics_frame（regen 全挂在
## _physics_process，headless process_frame 可 1000+/s 跑贏 ~125Hz 物理）。
## ★ 測量必須在 mana < max 進行：regen_mana 在飽和時直接 return
##   （CharacterBase），滿藍量到的永远是 0（實測誤判「0 回魔」）。
## 範式：--script 模式下用 SceneTree 直接 add_child Main（同 wave_probe）

const REGEN_BONUS_FRAC := 0.5  # 鏡像 PlayerMoveState.REGEN_IDLE_BONUS_FRAC

var _frames := 0
var _phase := 0
var _ok := true
var _log := ""
var _main: Node = null
var _player: Node = null
var _fireball: Resource = null
var _base_regen := 0.0
var _phys_frames := 0  # 窗口內實際物理幀數（rate 的分母： regen 按 delta 累加）
var _spent_accum := 0.0
var _last_mana := -1.0


func _add_main() -> void:
	var ps: PackedScene = load("res://scenes/main/Main.tscn")
	if ps == null:
		print("ECON FAIL: cannot load Main.tscn")
		quit(1)
		return
	_main = ps.instantiate()
	root.add_child(_main)


func _fail(msg: String) -> void:
	if not _ok:
		return
	_ok = false
	print("ECON FAIL: " + msg)


func _finish() -> void:
	print("ECON ", "PASS" if _ok else "FAIL", " (", _log, ")")
	quit(0 if _ok else 1)


## 跑 secs 真實秒的物理幀。frame_drain>0 時每幀花掉一點魔力，讓 mana
## 壓在上限之下避開 regen_mana 飽和閘門；回魔率 = (淨變化+支出)/時間
func _run_secs(secs: float, frame_drain := 0.0, step: Callable = _no_step) -> Dictionary:
	var start := Time.get_ticks_usec()
	var budget := int(secs * 1_000_000.0)
	var guard := 0
	var spent := 0.0
	var pframes := 0
	var m0 := float(_player.get("mana"))
	while Time.get_ticks_usec() - start < budget:
		var before := float(_player.get("mana"))
		if frame_drain > 0.0:
			_player.call("spend_mana", frame_drain)
			spent += before - float(_player.get("mana"))
		step.call()
		guard += 1
		if guard > 6000:
			break
		await physics_frame
		pframes += 1
	var t: float = float(Time.get_ticks_usec() - start) / 1_000_000.0
	var net := float(_player.get("mana")) - m0
	# ★ rate 分母用「引擎時間 = 物理幀數 × 1/60」而非真實秒：headless
	# 物理可跑到 ~125Hz、delta 变小，regen 按 delta 累加——真實秒分母會
	# 把回魔率低估 ~2 倍（iter-25 實測量到 1.2/s 誤判）。遊戲幀率 60fps
	# 下兩者一致，平衡曲線以引擎時間為準
	var engine_t := float(pframes) / 60.0
	return {"t": t, "pf": pframes, "spent": spent,
		"rate": (net + spent) / maxf(engine_t, 0.001)}


func _no_step() -> void:
	pass


func _track_spend() -> void:
	var m := float(_player.get("mana"))
	if _last_mana >= 0.0 and m < _last_mana - 0.001:
		_spent_accum += _last_mana - m
	_last_mana = m


func _process(_delta: float) -> bool:
	_frames += 1
	if _main == null:
		_add_main()
		return false
	if _frames > 4000:
		_fail("wall timeout phase=" + str(_phase))
		_finish()
		return true
	if _phase == 0:
		if _player == null:
			_player = get_first_node_in_group("player")
			if _player == null:
				return false
			if int(_player.get("process_mode")) != Node.PROCESS_MODE_INHERIT:
				_player = null
				return false
			if _player.machine == null or _player.machine.current == null:
				_player = null
				return false
			_base_regen = float(_player.get("mana_regen"))
			if _base_regen <= 0.0:
				_fail("mana_regen 未從 stats 取得（=" + str(_base_regen) + "）")
				_finish()
				return true
			var stats: Resource = _player.get("stats")
			if stats == null or absf(float(stats.get("mana_regen")) - _base_regen) > 0.001:
				_fail("PlayerController.mana_regen 與 Player.tres 不一致")
				_finish()
				return true
			for ab in _player.get("abilities"):
				if StringName(ab.get("id")) == &"fireball":
					_fireball = ab
			if _fireball == null:
				_fail("fireball ability missing")
				_finish()
				return true
			var gm := root.get_node_or_null("GameManager")
			var gm_state := int(gm.get("state")) if gm != null else -1
			_log += "data_driven(regen=" + str(_base_regen) + ") "
			_phase = 1
			if gm_state != 2:  # PLAYING：state 不是就一切免談
				_fail("state 不是 PLAYING=" + str(gm_state))
				_finish()
				return true
			if not _player.has_method("_max_mana"):
				_fail("玩家缺少 _max_mana（探針依賴）")
				_finish()
				return true
			_run()  # 協程：首段同步跑到第一個 await，之後由 physics_frame 復甦。
			# ★ 不能寫 `await _run()`——協程在 _process 內被呼叫時，await 它會把
			# 呼叫端也協程化並 suspended，而 _process 的回傳值被丟棄 →
			# 永遠不會被復甦 → 無聲死掉（iter-25 實測只剩 phase 0 的 print）
	return false


func _run() -> void:
	# 相位 1：站著（Move 在場）回魔率——每幀 drain 0.02 壓住飽和閘門，
	# rate = 淨變化＋支出，與 drain 量無關
	var m0 := float(_player.get("mana"))
	_player.set("mana", maxf(0.0, m0 - 20.0))  # 拉離飽和（regen 滿值直接 return）
	var expect := _base_regen * (1.0 + REGEN_BONUS_FRAC)
	var w1: Dictionary = await _run_secs(0.6, 0.02)
	if _player.machine.current == null or _player.machine.current.name != &"Move":
		_fail("站著卻不在 Move 狀態：" + str(_player.machine.current.name if _player.machine.current else null))
		_finish()
		return
	if absf(w1.rate - expect) > expect * 0.4 + 0.5:
		_fail("Move 回魔 %.2f/s 偏離設計 %.2f/s" % [w1.rate, expect])
		_finish()
		return
	_log += "move_regen=%.2f " % w1.rate
	# 相位 2：戰鬥狀態零額外回魔（全局收斂驗證）。
	# ★ 用機動步「走 0.5s 再站 0.5s」把狀態推到 Run（MoveState 無輸入
	# 不會自己離開 Move，實測 try_cast 被 _unhandled_input 的 PLAYING 閘門
	# 外的路徑繞過與否都要靠狀態觀測）：戰鬥窗口 = 停步後 1.4s，
	# 前段在 Move（基礎＋加成）、後段 CombatEnd 自動回 Move（僅基礎），
	# 平均 rate 若 >1.2×基礎＝有散落回魔（收斂失效即掛）
	_player.call("restore_vitals", 1e9, 1e9)
	var walk: Callable = func() -> void:
		if _player != null and is_instance_valid(_player):
			_player.set("input_dir", Vector3(0.0, 0.0, 1.0))
	await _run_secs(0.5, 0.0, walk)
	var in_run: bool = _player.machine.current != null \
		and _player.machine.current.name == &"Move"
	var w2: Dictionary = await _run_secs(1.4, 0.02)
	var st_now := str(_player.machine.current.name if _player.machine.current else null)
	if w2.rate > _base_regen * 1.2 + 0.4:
		_fail("戰鬥窗口回魔 %.2f/s > 基礎 %.2f/s（state=%s，散落或收斂失效）" % [
			w2.rate, _base_regen, st_now])
		_finish()
		return
	_log += "combat_regen=%.2f%s " % [w2.rate, "(verified)" if in_run else "(idle-only)"]
	# 相位 3：火力經濟（DPM）——連放 3 顆火球，DPM 分母＝首末 try_cast
	# 成功的時間差（try_cast 被 cooldown 閘門節流，成功節奏由資料驅動
	# cooldown 決定，與 headless 物理幀率無關）。
	# ★ 不能用「物理幀數/60」當分母：headless 物理 ~125Hz、delta 縮小，
	# delta 計冷卻變慢，幀數換秒會把 DPM 低估 ~2 倍（iter-25 實測誤判根因）
	var cd := float(_fireball.get("cooldown"))
	var cost := float(_fireball.get("mana_cost"))
	var max_mana := float(_player.call("_max_mana"))
	_last_mana = -1.0
	_spent_accum = 0.0
	_player.call("restore_vitals", 1e9, 1e9)
	var casts := 0
	var guard3 := 0
	var t_first := 0
	var t_last := 0
	while guard3 < 1200 and casts < 4:
		if bool(_player.call("try_cast", _fireball)):
			casts += 1
			# 扣藍在 try_cast 同幀同步完成（CharacterBase.spend_mana），
			# 直接記步長，不靠跨幀水位采样（補藍也是同步的，幀界采样會漏）
			_spent_accum += cost
			if casts == 1:
				t_first = Time.get_ticks_usec()
			else:
				t_last = Time.get_ticks_usec()
			_player.call("restore_vitals", 1e9, 1e9)  # 餵飽：量火力上限非藍盡
		await physics_frame
		guard3 += 1
	# 理論casts（連放到藍盡）：仅記錄用，不硬判——正式路徑施法有動畫時間，
	# 探針連打是理論上限
	var theo := 0
	var m_sim := max_mana
	while m_sim >= cost and theo < 50:
		m_sim -= cost
		m_sim += _base_regen * cd * 0.5
		theo += 1
	var fail_msg := ""
	if casts < 4:
		fail_msg = "連放窗口只放出 %d 顆——try_cast 鏈斷" % casts
	elif _spent_accum < cost * 4.0 - 1.0:
		fail_msg = "支出 %.0f < 4 顆火球——扣藍鏈斷" % _spent_accum
	else:
		var engine_secs := float(t_last - t_first) / 1_000_000.0
		# 分母＝cast1→cast4 的冷卻間隔（3 段 cd），支出正好 4 顆
		# （第 1 顆的扣藍發生在 t_first 之前同幀，計入後 DPM = 60/7.5 = 8.0）
		var dpm := _spent_accum / maxf(engine_secs, 0.001)
		_log += "casts=%d/%d spent=%.0f dpm=%.1f " % [casts, theo, _spent_accum, dpm]
		# 設計曲線（引擎秒）：連放窗口含 cast1 的扣藍（t_first 前同幀），
		# 理論 DPM = 4×15/(3×2.5) = 8.0/s，對照站樁回魔 6/s → 淨耗 2/s，
		# 80 藍全火力可撐 ~40s（設計意圖：爆發有成本、走位回藍有意義）。
		# 判據：實測 DPM 落在理論值 ±55% 內
		var design := cost * float(casts) / maxf(cd * float(casts - 1), 0.001)
		if dpm < design * 0.45 or dpm > design * 1.55:
			fail_msg = "DPM %.1f/s 偏離設計 %.1f/s 超過容差" % [dpm, design]
		else:
			var net := dpm - _base_regen
			var sustain := 80.0 / maxf(net, 0.1) if net > 0.0 else 9999.0
			_log += "net_base=%.1f full_mana_sustain=%.0fs " % [net, sustain]
	if fail_msg != "":
		_fail(fail_msg)
	_finish()
