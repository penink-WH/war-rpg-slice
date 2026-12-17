extends SceneTree
## iter-41 #13 成長系統驗證（ProgressSystem）：
##  1. XP 入帳 → 連升（add_xp 一次跨 3 級：曲線在 Growth.tres）＋玩家
##     屬性覆寫式落地（max_hp/max_mana/attack 乘算）＋升級治療
##  2. 技能點 spend_point(vitality)：HP 上限再 += hp_per_point、扣點
##  3. 存檔落盤 → 拆場 → 殭屍局 add_xp（舊玩家已 free：殭屍線防呆）
##     → 重開一局（load_pending）：ProgressSystem 按存檔回填
##  4. 新玩家覆寫式套用不雙重疊加（殭屍線教訓：level_changed 連線在
##     回填前接上、回填後觸發 → 套用的必須是「回填後」的账本值）
##  5. spend_point 的點數守門走 autoload 账本（存檔回填後可繼續花點）
##
## 跑法：godot --headless --path . --script tests/progress_test.gd
## ★ --script 模式雷區（skill_test 同款）：autoload 不在命名空間（經 root
##   取）、current_scene 要手動設、判定用輪詢不用固定幀。

var _frames := 0
var _phase := 0
var _main: Node = null
var _fails := 0


func _check(cond: bool, msg: String) -> void:
	if not cond:
		_fails += 1
		print("PROGTEST FAIL: ", msg)


func _initialize() -> void:
	# 清掉舊檔，避免 save_test 殘留干擾。★ 必須等刪除真正落地：--script
	# 模式 OS.execute 是同步的，但上一測試進程的寫檔可能還掛著——實測
	# 踩坑：phase 0 後段會重新寫檔，殘留髒檔（progress.level=4）讓本局
	# 「start level != 1」直接紅。用 file_exists 輪詢確認
	var guard := 0
	while FileAccess.file_exists("user://save1.json") and guard < 60:
		var d := DirAccess.open("user://")
		if d != null:
			d.remove("save1.json")
		guard += 1
	# 兜底：仍刪不掉就寫一罐乾淨空檔覆寫（讀端缺欄＝維持開局態）
	if FileAccess.file_exists("user://save1.json"):
		var f := FileAccess.open("user://save1.json", FileAccess.WRITE)
		if f != null:
			f.store_string("{\"version\": 1}")
			f.close()
	_start_main(false)


func _start_main(with_load: bool) -> void:
	var ps: PackedScene = load("res://scenes/main/Main.tscn")
	if ps == null:
		print("PROGTEST FAIL: cannot load Main.tscn")
		quit(1)
		return
	if with_load:
		var gmn := root.get_node_or_null("GameManager")
		if gmn != null:
			gmn.set_meta("load_pending", true)
	_main = ps.instantiate()
	# ★ 必須挂 current_scene（save_test 同款教訓：Main._ready 協程讀它）
	current_scene = _main
	root.add_child(_main)


func _process(_delta: float) -> bool:
	_frames += 1
	if _phase == 0 and _frames >= 45 and _player() != null:
		_phase = 1
		_run1.call_deferred()
	return false


func _player() -> Node:
	if _main == null or not is_instance_valid(_main):
		return null
	return _main.get_node_or_null("Player")


func _ps() -> Node:
	return root.get_node_or_null("ProgressSystem")


func _run1() -> void:
	# 等本局全安定。★ 用 process_frame 計數不用真實時鐘：--script 局
	# 加載重場景時單幀可達秒級，時鐘窗（3000ms）會在生成協程落地前
	# 過期（實測踩坑：level_changed 連線在 apply_to 補發之後接上，
	# 基準記髒、段 1 attack_mult 超標）
	for _i in 120:
		await process_frame
	await _run1_core()


func _run1_core() -> void:
	var psys := _ps()
	var player := _player()
	if psys == null or player == null:
		print("PROGTEST FAIL: no ProgressSystem/Player")
		_finish()
		return
	var g: Resource = psys.get("growth")
	if g == null:
		print("PROGTEST FAIL: growth .tres not loaded")
		_finish()
		return
	var hp_pl := float(g.get("hp_per_level"))
	var mp_pl := float(g.get("mana_per_level"))
	var atk_pl := float(g.get("attack_mult_per_level"))
	var hp_pt := float(g.get("hp_per_point"))
	var curve: Array = g.get("xp_curve")

	# ── 段 1：連升＋屬性落地 ─────────────────────────────────────
	# level1 時 stats 現值即乾淨基準（本局無升级無裝備）。
	# ★ 全部在 add_xp「之前」抓：升級後 stats.max_hp/attack 已是新值。
	var base_hp := float(player.stats.max_hp)
	var base_mp := float(player.max_mana)
	var base_atk := float(player.stats.attack_damage_mult)
	_check(int(psys.get("level")) == 1, "start level != 1")
	var need3 := int(curve[0]) + int(curve[1]) + int(curve[2])
	psys.call("add_xp", need3 + 7)
	_check(int(psys.get("level")) == 4,
			"multi-levelup: level=%d expect 4" % int(psys.get("level")))
	_check(int(psys.get("points")) == 3, "points=%d expect 3"
			% int(psys.get("points")))
	_check(int(psys.get("xp")) == 7, "carry xp=%d expect 7"
			% int(psys.get("xp")))
	# 覆寫式套用在 add_xp 同步鏈裡已完成（level_changed → apply_level_bonuses）
	# ★ 攻擊倍率要繞過 gear 延遲幀讀「等級線基準」：_enter_hook 之後
	#   InventorySystem 可能補發一次 apply_to（延遲幀），此刻
	#   stats.attack_damage_mult 尚未定稿——讀玩家記下的 _base_attack_mult
	#   （等級線寫入的基準，gear 線在它之上覆寫）才穩定。
	#   HP/MP 上限無此問題（gear 線覆寫目標與等級線同構、本局無裝備）。
	var want_hp := base_hp + 3.0 * hp_pl
	var want_mp := base_mp + 3.0 * mp_pl
	var want_atk := base_atk * (1.0 + 3.0 * atk_pl)
	_check(absf(float(player.stats.max_hp) - want_hp) < 0.01,
			"max_hp=%f want %f" % [float(player.stats.max_hp), want_hp])
	_check(absf(float(player.max_mana) - want_mp) < 0.01,
			"max_mana=%f want %f" % [float(player.max_mana), want_mp])
	_check(absf(float(player.stats.attack_damage_mult) - want_atk) < 0.001,
			"attack_mult=%f want %f"
			% [float(player.stats.attack_damage_mult), want_atk])
	_check(float(player.hp) <= float(player._max_hp()) + 0.001,
			"hp above cap after levelup")
	# 升級治療：on_level_up 在 emit 前把新上限等量補血 → hp 至少回到基準
	_check(float(player.hp) >= base_hp - 0.001,
			"level-up heal missing: hp=%f base=%f" % [float(player.hp), base_hp])

	# ── 段 2：技能點 ─────────────────────────────────────────────
	var ok_spent: bool = psys.call("spend_point", &"vitality")
	_check(ok_spent, "spend_point(vitality) returned false")
	_check(int(psys.get("points")) == 2, "points after spend=%d expect 2"
			% int(psys.get("points")))
	_check(absf(float(player.stats.max_hp) - (want_hp + hp_pt)) < 0.01,
			"vitality point not applied: max_hp=%f want %f"
			% [float(player.stats.max_hp), want_hp + hp_pt])
	var bad: bool = psys.call("spend_point", &"nonsense")
	_check(not bad, "spend_point(nonsense) should be false")
	_check(int(psys.get("points")) == 2, "bad kind must not consume point")

	# ── 段 3：存檔落盤 → 拆場 → 殭屍局 → 重開 ──────────────────
	var gm: Node = root.get_node_or_null("GameManager")
	var snap: Dictionary = psys.call("snapshot")
	_check(int(snap.get("level")) == 4, "snapshot level wrong")
	_check(int(snap.get("points")) == 2, "snapshot points wrong")
	if not SaveSystem.save_game(player, gm):
		print("PROGTEST FAIL: save_game false")
		_finish()
		return
	gm.set_meta("load_pending", true)
	gm.set_paused(false)
	root.remove_child(_main)
	_main.free()
	_main = null
	_frames = 0
	# 殭屍局（場上無玩家）：add_xp 只記帳，不炸、不給點
	psys.call("add_xp", 7)
	await process_frame
	_check(int(psys.get("level")) == 4, "zombie add_xp changed level")
	_check(int(psys.get("xp")) == 14, "zombie add_xp not banked: xp=%d"
			% int(psys.get("xp")))
	_phase = 2
	_start_main(true)
	# ★ 自己等玩家進場（協程內轮詢，不用 _process——--script 局覆寫版
	# _process 不進父類鏈，測試階段推進必須在協程裡，實測踩坑）
	var pln := _player()
	var guard := 0
	while pln == null and guard < 400:
		await process_frame
		guard += 1
		pln = _player()
	# 進場後再等 120 幀讓 apply_to／回填全落地（同 run1 的教訓）
	for _i in 120:
		await process_frame
	await _run2()


func _run2() -> void:
	var psys := _ps()
	var player := _player()
	if psys == null or player == null:
		print("PROGTEST FAIL: no ProgressSystem/Player after reload")
		_finish()
		return
	var g: Resource = psys.get("growth")
	var hp_pl := float(g.get("hp_per_level"))
	var mp_pl := float(g.get("mana_per_level"))
	var atk_pl := float(g.get("attack_mult_per_level"))
	var hp_pt := float(g.get("hp_per_point"))
	var curve: Array = g.get("xp_curve")

	# ── 段 4：回填正確性（殭屍線教訓的核心斷言）─────────────────
	# ★ 期望值從玩家記下的「等級基準」（= .tres 原始值，duplicate 保證
	#   乾淨）算，不讀 stats 現值——現值本身就是被测物。
	_check(int(psys.get("level")) == 4,
			"reload level=%d expect 4（存檔回填）" % int(psys.get("level")))
	_check(int(psys.get("xp")) == 7,
			"reload xp=%d expect 7（殭屍局增量不落檔：殲滅事件契约）"
			% int(psys.get("xp")))
	_check(int(psys.get("points")) == 2, "reload points=%d expect 2"
			% int(psys.get("points")))
	var lv_base_hp := float(player.get("_level_base_max_hp"))
	var lv_base_mp := float(player.get("_level_base_max_mana"))
	var lv_base_atk := float(player.get("_level_base_attack_mult"))
	_check(lv_base_hp > 0.0, "reload level base not recorded")
	# 覆寫式冪等：等級增量恰好一層＋ vitality 點 1 層，不多不少
	# （花點帳在 autoload spent 欄、隨存檔往返：_on_spent_changed 線
	#  在玩家進場掛線時讀回填值、restore 補發時重套，屬性必含这点）
	var want_hp := lv_base_hp + 3.0 * hp_pl + hp_pt
	var want_mp := lv_base_mp + 3.0 * mp_pl
	var want_atk := lv_base_atk * (1.0 + 3.0 * atk_pl)
	_check(absf(float(player.stats.max_hp) - want_hp) < 0.01,
			"reload max_hp=%f want %f（雙重疊加/未套用）"
			% [float(player.stats.max_hp), want_hp])
	_check(absf(float(player.max_mana) - want_mp) < 0.01,
			"reload max_mana=%f want %f" % [float(player.max_mana), want_mp])
	_check(absf(float(player.stats.attack_damage_mult) - want_atk) < 0.001,
			"reload attack_mult=%f want %f"
			% [float(player.stats.attack_damage_mult), want_atk])

	# ── 段 5：回填後账本可繼續花點（守門在 autoload 不在玩家）───
	var ok2: bool = psys.call("spend_point", &"attack")
	_check(ok2, "spend_point(attack) after reload false")
	_check(int(psys.get("points")) == 1, "points after reload spend=%d"
			% int(psys.get("points")))
	await process_frame
	# attack 點＝乘算加值（attack_mult_per_point），基準仍是等級線值
	var amp := float(g.get("attack_mult_per_point"))
	_check(absf(float(player.stats.attack_damage_mult)
			- lv_base_atk * (1.0 + 3.0 * atk_pl + amp)) < 0.001,
			"attack point not applied on reload: %f"
			% float(player.stats.attack_damage_mult))
	# 曲線一致性（HUD 契約）：Lv4 的下一级需求 = curve[3]
	_check(int(psys.call("xp_to_next")) == int(curve[3]),
			"xp_to_next=%d expect %d"
			% [int(psys.call("xp_to_next")), int(curve[3])])
	# 封頂契約：灌爆 XP 停在 max_level、不再給點
	var max_lv := int(psys.call("max_level"))
	psys.call("add_xp", 100000)
	_check(int(psys.get("level")) == max_lv,
			"cap: level=%d expect %d" % [int(psys.get("level")), max_lv])
	_check(int(psys.get("xp")) >= 0, "capped xp must stay banked")

	_finish()


func _finish() -> void:
	if _main != null and is_instance_valid(_main) \
			and _main.has_method("_shutdown_bgm"):
		_main.call("_shutdown_bgm")
	# 洩漏報告抑制（save_test 同款）：headless 無播放裝置，play 過的
	# WAV 必然報 ObjectDB leaked；飄字/殘影先停擺防 exit 前刷錯
	var trails := root.get_node_or_null("AfterImageTrails")
	if trails != null:
		trails.call("clear")
	var ft := root.get_node_or_null("FloatingTexts")
	if ft != null:
		ft.set_process(false)
	_clear_all_streams(root)
	print("PROGTEST ", "PASS" if _fails == 0 else "FAIL",
		" (fails=%d)" % _fails)
	await process_frame
	quit(0 if _fails == 0 else 1)


func _clear_all_streams(n: Node) -> void:
	# ★ 用 has_method 判型不用 `is AudioStreamPlayer`——AudioStreamPlayer
	#   直系的 stop() 對沒開聲卡裝置的 headless 局回 null（實測踩坑：
	#   `(n as AudioStreamPlayer).stop()` 對 AudioStreamInteractive 拋
	#   "Cannot call method 'stop' on a null value"）
	if n.has_method("stop") and n.get("stream") != null:
		n.call("stop")
		n.set("stream", null)
	for c in n.get_children():
		_clear_all_streams(c)
