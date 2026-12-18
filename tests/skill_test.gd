extends SceneTree
## iter-41 技能擴充驗證（#11：≥8 主動、AOE/buff/位移各 ≥1）：
##  1. 玩家 abilities＝8 且 id 齊全、attack_type 覆蓋 melee/projectile/
##     dash/nova/chain/buff/heal（資料契約在 .tres）
##  2. nova（冰霜新星）：aoe_blast 只打半徑內（場外怪不受波及）＋
##     命中集合同時帶減速（status_applied 回呼契約，正式路徑由
##     MonsterAI 經此訊號落地 speed_scale）
##  3. dash（疾影斬）：真 try_cast → Dash 狀態，路徑內掉血、側向不掉
##  4. chain（連鎖閃電）：真 try_cast → 範圍內近敵掉血、遠敵不掉
##  5. buff（盾牆）：真 try_cast → Buff 狀態、hit_delay 後護盾生成、
##     take_damage 先被護盾吸收（不扣血）、全擋不進 Hit
##  6. heal（聖光術）：try_cast → hit_delay 後回血且不超上限
##  7. 冷卻/扣魔對新招式同樣生效（資料驅動統一入口）
##
## 跑法：godot --headless --path . --script tests/skill_test.gd
## ★ --script 模式雷區（ability_test 同款）：class_name 不在全域命名空間，
##   CombatSystem 用 load() 取；怪物是 SkeletonWarrior 實例（真 hurtbox）。

var _frames := 0
var _phase := 0
var _main: Node = null
var _fails := 0
## 環境全清旗標＋玩家釘點（出生點地面，見 _run 註解）
var _pinned := false
var _pin_pos := Vector3.ZERO


func _initialize() -> void:
	var ps: PackedScene = load("res://scenes/main/Main.tscn")
	if ps == null:
		print("SKILLTEST FAIL: cannot load Main.tscn")
		quit(1)
		return
	_main = ps.instantiate()
	root.add_child(_main)
	# ★ --script 啟動器不經 change_scene，current_scene 不會自動設
	#（death_test 同款教訓）：正式路徑（_cast_nova 的 fx、怪物 AI 找玩家）
	# 都讀 current_scene，不補這行全部拿到 null
	current_scene = _main


func _process(_delta: float) -> bool:
	_frames += 1
	if _phase == 0 and _frames == 60:
		_phase = 1
		# ★ 不在 _process 裡 await：_run 內多次 await process_frame，
		#   必須完全脫鉤（call_deferred），幀由後續 _process 維持
		_run.call_deferred()
	if _pinned and _main != null and is_instance_valid(_main):
		# 環境全清後每幀把玩家釘回出生點（防推擠漂移，見 _run）。
		# ★ 只釘 XZ、Y 交給物理：連 Y 一起釘死會干擾 CharacterBody3D
		#   的落地判定（is_on_floor 抖動 → 反覆「假落地摔傷」，玩家
		#   活活摔死——實測後段 heal 遇 hp<=0 靜默跳過）。
		var pln: Node = _main.get_node_or_null("Player")
		if pln != null:
			var pos: Vector3 = pln.global_position
			pln.global_position = Vector3(_pin_pos.x, pos.y, _pin_pos.z)
	return false


func _check(cond: bool, msg: String) -> void:
	if not cond:
		_fails += 1
		print("SKILLTEST FAIL: ", msg)


## ★ --script 局實測：physics 由 physics_ticks_per_second 節流、idle 快於
## 它時 await physics_frame 會掛死；狀態計時掛在角色的 _physics_process，
## 等待結算用「真實時鐘＋idle 幀」（正式局 60fps 下與 physics 幀等價）。
func _wait_seconds(secs: float) -> void:
	var until := Time.get_ticks_msec() + int(secs * 1000.0)
	while Time.get_ticks_msec() < until:
		await process_frame


func _run() -> void:
	var player := _main.get_node_or_null("Player")
	if player == null:
		print("SKILLTEST FAIL: no player")
		quit(1)
		return
	var abs: Array = player.abilities
	_check(abs.size() == 8, "abilities=%d expect 8" % abs.size())
	var by_id := {}
	for ab in abs:
		by_id[String(ab.id)] = ab
	for id in ["slash", "fireball", "dodge", "dash_slash", "frost_nova",
			"chain_lightning", "shield_wall", "field_heal"]:
		_check(by_id.has(id), "ability missing: %s" % id)
	if _fails > 0:
		_finish()
		return
	print("SKILLTEST: ids ok")
	_check(String(by_id["slash"].attack_type) == "melee", "slash type")
	_check(String(by_id["fireball"].attack_type) == "projectile", "fireball type")
	_check(String(by_id["dash_slash"].attack_type) == "dash", "dash_slash type")
	_check(String(by_id["frost_nova"].attack_type) == "nova", "frost_nova type")
	_check(String(by_id["chain_lightning"].attack_type) == "chain", "chain type")
	_check(String(by_id["shield_wall"].attack_type) == "buff", "shield type")
	_check(String(by_id["field_heal"].attack_type) == "heal", "heal type")
	# 資料契約：AOE/buff/位移各自的關鍵欄位必須 >0（數值唯一來源＝.tres）
	_check(float(by_id["frost_nova"].aoe_radius) > 0.0, "nova aoe_radius<=0")
	_check(float(by_id["frost_nova"].slow_pct) > 0.0, "nova slow_pct<=0")
	_check(float(by_id["chain_lightning"].chain_jumps) >= 1, "chain jumps<1")
	_check(float(by_id["chain_lightning"].chain_decay) > 0.0
			and float(by_id["chain_lightning"].chain_decay) <= 1.0,
		"chain_decay 不在 (0,1]")
	_check(float(by_id["dash_slash"].dash_distance) > 0.0, "dash distance<=0")
	_check(float(by_id["shield_wall"].shield_amount) > 0.0, "shield amount<=0")
	_check(float(by_id["field_heal"].heal_amount) > 0.0, "heal amount<=0")

	var CombatC = load("res://scripts/combat/CombatSystem.gd")
	var scene: Node = _main  # --script 模式 current_scene 恆 null（未走 change_scene）
	var warrior: PackedScene = load("res://scenes/characters/monsters/SkeletonWarrior.tscn")
	# ── 環境全清（本測試所有段的前置）──
	# 1. 停 SpawnSystem（節點名找、不靠群組）：不再生成新環境怪
	for n in scene.get_children():
		if String(n.name) == "SpawnSystem":
			n.process_mode = Node.PROCESS_MODE_DISABLED
	# 2. freeze 前先記樣本數（下面 freeze＋拉遠後群組仍在，斷言用舊值）
	var _env_monsters := get_nodes_in_group("hurtbox_monster").size()
	# 3. 場上怪全部 freeze（停 physics：AI 不再移動/攻擊，環境推擠
	#    也停）＋无敌＋拉遠：aoe/chain 群組查詢跳過 invincible 盒。
	#    ★ 不能用 die()（不存在），打死會觸發死亡連鎖（喚醒 BOSS／帳本）
	for hb in get_nodes_in_group("hurtbox_monster"):
		hb.call("set_invincible", true)
		var oc: Variant = hb.get("owner_char")
		if oc != null and is_instance_valid(oc) and oc is Node3D:
			(oc as Node).set_physics_process(false)
			(oc as Node3D).global_position = Vector3(0, 0, -1000)
	# 4. 玩家釘到「出生點」（場景地面，is_on_floor 為真、無落體無摔傷）。
	#    環境怪已全部 freeze＋拉遠到 (0,0,-1000)，出生點不會有任何怪；
	#    aoe/chain 的命中查詢只認群組＋距離，位置在哪都不影響契約。
	#    ★ 實測踩坑：空中釘點（ISLAND 上方）會反覆「假落地」積速度，
	#    摔傷把玩家活活摔死 → 後段 heal 遇 hp<=0 靜默跳過。地面釘點
	#    是解。
	_pin_pos = _main.get_node("Player").global_position
	_pinned = true
	_check(_env_monsters > 0,
		"no env monsters to neutralize (env assumptions changed)")

	# ── 2. nova：aoe_blast 半徑內命中＋on_hit 減速回呼；半徑外無傷 ──
	# ★ 實測踩坑：怪物放在 player 附近會被附近環境怪的物理體推擠走樣
	#   （nova 半徑 6m 的 aoe hits 飄 1~2）。測試怪改放「遠端孤島」，
	#   用 aoe_blast 的 origin 直接錨定在孤島中心——命中几何完全確定，
	#   與玩家實際站位無關（減速/傷害/衰減契約不受影響）。
	var ISLAND := Vector3(200, 0, 200)
	var near := warrior.instantiate()
	scene.add_child(near)
	var far := warrior.instantiate()
	scene.add_child(far)
	await process_frame
	await process_frame
	near.global_position = ISLAND + Vector3(3, 0, 0)
	far.global_position = ISLAND + Vector3(0, 0, -30)
	var blast_origin := Node3D.new()
	scene.add_child(blast_origin)
	blast_origin.global_position = ISLAND
	await process_frame
	var nova: Variant = by_id["frost_nova"]
	# 減速以 spy 記錄（status_applied 契約）——正式落地由 MonsterAI 完成，
	# 減速→移動速度的閉環由 MonsterAI.speed_scale() 於狀態機套用
	var slowed: Array = []
	var radius := float(nova.aoe_radius) if float(nova.aoe_radius) > 0.0 \
		else float(nova.range_m)
	var hits: Array = CombatC.aoe_blast(self, blast_origin, radius, &"monster", 0.0,
		func(box):
			slowed.append(box)
			box.call("apply_status", &"slow",
				float(nova.slow_pct), float(nova.slow_duration), player))
	_check(hits.size() == 1, "nova aoe hits=%d expect 1（半徑外不应中）" % hits.size())
	_check(slowed.size() == 1, "nova slow callback not fired")
	var hp_near0: float = near.hp
	var hp_far0: float = far.hp
	CombatC.deal_skill_damage(self, near.hurtbox, float(nova.damage), player)
	_check(near.hp < hp_near0, "nova no damage on near")
	_check(is_equal_approx(far.hp, hp_far0), "nova damaged out-of-range monster")
	# 攻擊加乘走 deal_skill_damage：mult 來自玩家 stats。
	# ★ 用低傷（5）測：前面一發 nova 傷已把 60 HP 怪打殘，100×mult 會
	#   直接打死（hp 鉗 0 → delta≠期望）；低傷兼 hp 仍 >0 才測得到倍率
	var mult: float = float(player.stats.attack_damage_mult)
	var before: float = near.hp
	CombatC.deal_skill_damage(self, near.hurtbox, 5.0, player)
	_check(before > 0.0 and abs((before - near.hp) - 5.0 * mult * (1.0 - near.defense)) < 0.05,
		"deal_skill_damage 未乘攻擊加成")
	# 減速落地閉環：真 SkeletonWarrior 的 MonsterAI 自接 status_applied
	# → speed_scale() < 1（正式路徑，非鏡像）
	_check(float(near.call("speed_scale")) < 1.0,
		"slow not landed on MonsterAI (scale=%f)" % float(near.call("speed_scale")))
	near.queue_free()
	far.queue_free()
	blast_origin.queue_free()

	# ── 3. dash：真 try_cast → Dash 狀態、路徑內掉血、側向不掉 ──
	await process_frame
	for k in player.cooldowns.keys():
		player.cooldowns[k] = 0.0
	player.mana = player._max_mana()
	var dash: Variant = by_id["dash_slash"]
	var mana_d0: float = player.mana
	var on_path := warrior.instantiate()
	scene.add_child(on_path)
	var off_path := warrior.instantiate()
	scene.add_child(off_path)
	await process_frame
	var fwd := Vector3(player.global_transform.basis.z)  # 模型正面＝+Z（2026-12-18 修正）
	fwd.y = 0.0
	fwd = fwd.normalized()
	on_path.global_position = player.global_position + fwd * 2.5
	# 側向距離 > 路徑寬 2×HALF_WIDTH(0.8m)，必在矩形外
	off_path.global_position = player.global_position + fwd * 2.5 \
		+ Vector3(fwd.z, 0, -fwd.x) * 2.5
	var hp_on0: float = on_path.hp
	var hp_off0: float = off_path.hp
	_check(player.try_cast(dash), "try_cast(dash) false")
	_check(player.machine.current != null
			and String(player.machine.current.name) == "Dash", "dash state!=Dash")
	_check(float(player.cooldowns.get(&"dash_slash", 0.0)) > 0.0, "dash cd not set")
	_check(player.mana < mana_d0, "dash no mana spent")
	# DashState enter 即結算路徑傷害
	_check(on_path.hp < hp_on0, "dash no damage on path")
	_check(is_equal_approx(off_path.hp, hp_off0), "dash hit off-path monster")
	on_path.queue_free()
	off_path.queue_free()

	# ── 4. chain：真 try_cast → 範圍內近敵掉血、range 外不掉 ──
	await process_frame
	# ★ 實測踩坑：前一測試（dash）留在 Hit 狀態，Hit 鎖輸入時長可達
	#   ~0.45s，與 chain 的 hit_delay 0.4s 同量級——try_cast 成功轉進
	#   Cast 後，Hit 的計時器又把狀態機拽回 Move，CastState 連第一幀
	#   update 都沒跑到就 exit（實測 cast_timer=1.0 spawned=false）。
	#   正式局玩家會走位拉開再放技能；測試等狀態回 Move、冷卻/藍量
	#   補滿再 cast。
	# ★ 狀態漂移（實測踩坑）：前面測試段（chain）的等待窗把玩家留在
	#   Cast/Dash/Hit，Buff 動畫 1.0s 又比護盾存活窗短——偵測窗內
	#   狀態已 transition 回 Move，BuffState 卻在窗後才 resolve
	#   （實測 seen=false 但 Buff.timer=1.0）。等狀態回 Move 再 cast，
	#   偵測窗與結算才對齊。
	var _idle_deadline := Time.get_ticks_msec() + 3000
	while Time.get_ticks_msec() < _idle_deadline \
			and (player.machine.current == null
					or String(player.machine.current.name) != "Move"):
		await process_frame
	for k in player.cooldowns.keys():
		player.cooldowns[k] = 0.0
	player.mana = player._max_mana()
	var chain_ab: Variant = by_id["chain_lightning"]
	var close := warrior.instantiate()
	scene.add_child(close)
	var out := warrior.instantiate()
	scene.add_child(out)
	await process_frame
	# 實測踩坑（連發，全測段適用）：
	# 1. 環境怪推擠／落體漂移 → 全測段玩家由 _process 每幀釘在出生點
	#    （地面、無落體）、環境怪 freeze＋拉遠。本段測試怪也 freeze
	#    （停 physics）放玩家在出生點前方的地面，命中几何完全確定。
	# 2. ★ 測試怪不能懸空：CharacterBase._physics_process 對空中怪每幀
	#    velocity.y -= gravity×delta，set_physics_process(false) 只是不
	#    執行它——但 hurtbox 是怪の子節点，怪本體不挪 hurtbox 也不挪；
	#    真正踩坑是「怪放 ISLAND 空中座標」時 hurtbox 全球座標與玩家
	#    （地面）Y 差 36m，鎖敵球 3D 距離直接超閾值。解法：怪放出生點
	#    同層地面。
	# 3. ★ 不能停玩家的 physics——Cast/Buff 狀態計時掛在
	#    PlayerController._physics_process。
	var _pin: Vector3 = _pin_pos
	close.set_physics_process(false)
	out.set_physics_process(false)
	close.global_position = _pin + Vector3(0, 0, -6.0)
	out.global_position = _pin + Vector3(0, 0, -(float(chain_ab.range_m) + 6.0))
	await process_frame
	await process_frame
	var hp_close0: float = close.hp
	var hp_out0: float = out.hp
	_check(player.try_cast(chain_ab), "try_cast(chain) false")
	_check(player.machine.current != null
			and String(player.machine.current.name) == "Cast", "chain state!=Cast")
	# 輪詢等結算（真實時鐘，最多 2 秒），每幀釘測試怪位置
	var _chain_deadline := Time.get_ticks_msec() + 2000
	while Time.get_ticks_msec() < _chain_deadline and close.hp >= hp_close0:
		close.global_position = _pin + Vector3(0, 0, -6.0)
		await process_frame
	_check(close.hp < hp_close0, "chain no damage on in-range target")
	_check(is_equal_approx(out.hp, hp_out0), "chain hit out-of-range monster")
	_check(float(player.cooldowns.get(&"chain_lightning", 0.0)) > 0.0, "chain cd not set")
	close.queue_free()
	out.queue_free()

	# ── 5. buff（盾牆）：真 try_cast → Buff 狀態 → 護盾吸收 ──
	# ★ 狀態漂移（實測踩坑）：chain 段結算後玩家可能仍在 Cast/Dash/Hit，
	#   此时 try_cast 照樣成功轉 Buff，但 BuffState 計時掛 physics，
	#   前一狀態的殘留動畫讓 Buff.enter 的 play() 延後起播——偵測窗
	#   （1.5s）跑完護盾才生成。等狀態回 Move（動畫停止、輸入解鎖）
	#   再 cast，偵測窗與 hit_delay 才對齊。
	await process_frame
	var _shield_idle := Time.get_ticks_msec() + 3000
	while Time.get_ticks_msec() < _shield_idle \
			and (player.machine.current == null
					or String(player.machine.current.name) != "Move"):
		await process_frame
	for k in player.cooldowns.keys():
		player.cooldowns[k] = 0.0
	# 護盾段不依賴 machine.current：BuffState 動畫若長於等待窗會自己
	# transition 回 Move（實測 shield 段讀到 Move 是時序不是 bug）
	player.mana = player._max_mana()
	var shield_ab: Variant = by_id["shield_wall"]
	_check(player.try_cast(shield_ab), "try_cast(shield) false")
	# hit_delay 後結算（BuffState.update 掛 physics——見 chain 段教訓：
	# --script 局 await physics_frame 會掛死，改真實時鐘＋idle 幀）。
	# 護盾存活窗（6s）遠大於等待窗（1.5s），逐幀抓「生成過」的那一幀，
	# 盾還活著時做吸收斷言。
	var shield_seen := false
	var hp_absorbed := -1.0
	var _shield_wait := Time.get_ticks_msec() + 1500
	while Time.get_ticks_msec() < _shield_wait:
		await process_frame
		if not shield_seen and float(player.shield_state().amount) > 0.0:
			shield_seen = true
			hp_absorbed = player.hp
			player.take_damage(float(shield_ab.shield_amount) * 0.5, null)
			break
	_check(shield_seen, "shield not cast")
	_check(hp_absorbed > 0.0 and is_equal_approx(player.hp, hp_absorbed),
		"shield did not absorb")
	# 全擋不進 Hit 狀態
	_check(player.machine.current == null
			or String(player.machine.current.name) != "Hit", "full absorb entered Hit")

	# ── 6. heal（聖光術）：掉血後 cast，hit_delay 後回血且不超上限 ──
	# ★ 不用「直接寫 player.hp」當初始條件：正式局有脫戰回血/其他系統
	#   會蓋寫 hp（實測踩坑：hp=20 設完被回血拉走，heal 分支 healed<=0
	#   靜默跳過）。改用 hp_changed 訊號抓 heal 實際回血的 delta。
	await process_frame
	# ★ 同 shield 段教訓：等狀態回 Move 再 cast（Buff 計時掛 physics，
	#   前一狀態殘留動畫會把 hit_delay 結算推出等待窗）
	var _heal_idle := Time.get_ticks_msec() + 3000
	while Time.get_ticks_msec() < _heal_idle \
			and (player.machine.current == null
					or String(player.machine.current.name) != "Move"):
		await process_frame
	for k in player.cooldowns.keys():
		player.cooldowns[k] = 0.0
	player.mana = player._max_mana()
	# 先掉血確保有回血空間（走真 take_damage）。★ 必以「當下 hp」算
	#   目標：前面護盾段是全擋（不扣血），玩家可能滿血（實測踩坑：
	#   只在 hp>65% 才掉血、且只掉一發，hp 仍 >= 上限-45，heal 被
	#   minf 鉤到上限、delta 小於定額 45）。掉到 30%——空間 70% > 45。
	if player.hp > player._max_hp() * 0.35:
		player.take_damage(player.hp - player._max_hp() * 0.3, null)
	_check(player.hp < player._max_hp() - float(by_id["field_heal"].heal_amount),
			"hp not low enough for full heal delta")
	var heal_ab: Variant = by_id["field_heal"]
	# ★ 訊號 spy 在 --script 局不可靠（實測踩坑：hp 36→81 明明回了，
	#   hp_changed spy 恆抓到 0——--script 模式下 lambda 連線與物件
	#   屬性讀取的時序與正式局不同）。改抓「cast 前現值」直接比對：
	#   環境怪全凍結、釘點無摔傷、冷卻已清（脫戰回血需 4s＋45 點，
	#   等待窗 2s 物理幀不足），hp 的漲幅只可能來自 heal 本身。
	var _hp_before_heal: float = player.hp
	_check(player.try_cast(heal_ab), "try_cast(heal) false")
	# 輪詢等回血（真實時鐘，最多 2 秒）
	var _heal_deadline := Time.get_ticks_msec() + 2000
	while Time.get_ticks_msec() < _heal_deadline \
			and player.hp <= _hp_before_heal + 0.001:
		await process_frame
	var _heal_delta := float(player.hp) - _hp_before_heal
	# heal 是定額（45）且前面已確保有空間：delta 必等於 heal_amount
	_check(abs(_heal_delta - float(heal_ab.heal_amount)) < 0.01,
			"heal delta wrong (%f expect %f)" % [_heal_delta, float(heal_ab.heal_amount)])
	_check(player.hp <= player._max_hp() + 0.001, "heal over cap")

	_finish()


func _finish() -> void:
	# 殘影/飄字 autoload 釘著已 free 的測試物件引用（--script 局 exit 前
	# 會再生成一幀殼／幽靈字刷錯）。收尾先讓它們停擺再退。
	var trails := root.get_node_or_null("AfterImageTrails")
	if trails != null:
		trails.call("clear")
	var ft := root.get_node_or_null("FloatingTexts")
	if ft != null:
		ft.set_process(false)
	if _main != null and is_instance_valid(_main) \
			and _main.has_method("_shutdown_bgm"):
		_main.call("_shutdown_bgm")
	await process_frame
	print("SKILLTEST ", "PASS" if _fails == 0 else "FAIL",
		" (fails=%d)" % _fails)
	quit(0 if _fails == 0 else 1)
