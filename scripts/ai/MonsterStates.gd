extends State
## 骷髏兵 AI：巡邏 -> 追擊 -> 近戰攻擊 -> 受擊 -> 死亡。
## 由 MonsterAI（父級控制節點）餵給本狀態 target 資訊。
## kind=BOSS 為將領：大範圍旋擊（動畫播完才進冷卻）＋ 週期召喚骷髏兵。

enum Kind { WARRIOR, MAGE, BOSS }

## 衝鋒命中玩家後補一刀重擊的冷卻（秒）。@export 註解不能跨行續行，
## 規則寫這裡：這是「同一個玩家」的冷卻（_charge_hit_target 記帳），
## 衝鋒途中換目標立刻可再撞——多目標不互相吃掉冷卻。

@export var kind: int = Kind.WARRIOR
@export var patrol_radius := 2.5
@export var sight_range := 8.0
@export var attack_range := 1.4
@export var mage_keep_distance := 5.0
@export var attack_cooldown := 1.8
## BOSS：旋擊動畫片段、攻擊冷卻（秒）、召喚間隔（秒）、每次召喚數
@export var boss_attack_anim: StringName = &"2H_Melee_Attack_Spin"
@export var boss_attack_cooldown := 3.4
@export var summon_interval := 12.0
@export var summon_count := 2
## BOSS：召喚動畫片段（Summon 狀態經 anim_override 使用）
@export var boss_summon_anim: StringName = &"Spellcast_Summon"
## BOSS：召喚用的骷髅兵場景（.tscn 由 SpawnSystem 注入，避免場景互相引用）
@export var summon_scene: PackedScene
## BOSS：鎮守點巡視半徑（未激活時在王座附近緩步巡場）
@export var boss_patrol_radius := 2.0
## BOSS：激活距離——玩家進入才怒吼開戰（觸發式戰鬥，不提前追擊）
@export var boss_activate_range := 10.0
## BOSS：低血狂暴閾值（HP 比例）。跌破後怒吼開戰＋旋擊/召喚冷卻縮短，
## 只狂暴一次（_enraged 錨定，脫戰回防不解除）
@export var boss_enrage_frac := 0.4
## BOSS：召喚間隔下限（狂暴後間隔遞減也不低於此，避免無限刷滿場）
@export var summon_interval_min := 6.0
## BOSS：召喚存活上限——場上怪（含佇列）達此數當次不召喚（與 wave 上限一致）
@export var summon_cap := 7
## BOSS 衝鋒：觸發距離（玩家拉出此距離且冷卻好 → 衝鋒補位，close-gap 技能，
## 專治「遠程風筝」。只在近身旋擊打不到人時才開，近身混戰不搶戲）
@export var charge_range := 6.0
## BOSS 衝鋒：冷卻（秒）。狂暴縮冷卻時與旋擊共用 ×0.6 規則
@export var charge_cooldown := 8.0
## BOSS 衝鋒：衝刺速度（m/s）
@export var charge_speed := 10.0
## BOSS 衝鋒：持續時間（秒），到點或撞中就停
@export var charge_duration := 0.75
## BOSS 衝鋒：撞擊傷害倍率（乘 melee_damage，基礎 16 → 24）
@export var charge_damage_mult := 1.5
## BOSS 衝鋒：動畫片段（素材庫無衝刺片段，Dodge_Forward 前撲最貼）
@export var boss_charge_anim: StringName = &"Dodge_Forward"
## 召喚動畫播完的兜底解鎖秒數（animation_finished 沒到也不卡死）
const _SUMMON_FALLBACK := 3.0
## 召喚體落地特效（地面塵爆貼花）與生成落地動畫
const SUMMON_BURST_FX := "res://scenes/fx/SummonBurst.tscn"
const SUMMON_SPAWN_ANIM: StringName = &"Spawn_Ground_Skeletons"


## BOSS 怒吼三件套：音效＋雙層聲波環（錯開高度更像衝擊波）＋鏡頭微震。
## RingFx 是 autoload；CameraShake 走註冊表，無相機時靜默略過（headless 測）。
func _play_roar(m: MonsterAI) -> void:
	Sfx.play_at(&"boss_roar", m.global_position, -2.0)
	var ring := get_node_or_null("/root/RingFx")
	if ring != null:
		ring.call("spawn_roar_ring", m.global_position, 0.0)
		ring.call("spawn_roar_ring", m.global_position, 0.35)
	CameraShake.add_shake(0.45, 0.5)
	# 怒吼＝重擊節拍：頓幀取 HEAVY（0.15×、0.1s），配 0.45 trauma 震動
	var hs := get_node_or_null("/root/HitStop")
	if hs != null:
		hs.call("bump", true)

var _home := Vector3.ZERO
var _patrol_target := Vector3.ZERO
var _wait := 0.0
var _atk_timer := 0.0
var _cast_timer := 0.0
var _summon_timer := 0.0
var _swing_active := false
## BOSS：是否已被玩家觸發激活（怒吼＋開戰）；激活前只巡場不追擊
var _aroused := false
## 截圖驗收專用（ScreenshotMode 設）：非空時未激活分支直接認領此目標，
## 繞開「物理幀順序讓 find_target 看到玩家舊位置」的時序問題。
## 預設 null＝正常遊戲路徑完全不受影響
var _force_target: Node3D = null
## BOSS：召喚動畫播放中（站定，播完由 on_anim_finished 或兜底解鎖）
var _summon_active := false
## BOSS：召喚體待動畫播完再落地（避免施法中途怪物先站出來）
var _summon_pending: Array = []
## 召喚體等 ModelHost 延遲掛好 anim 後播一次破土出場動畫
var _anim_wait: Array = []
var _summon_due := 0.0
var _roar_done := false
## BOSS：脱戰計時（玩家離開 sight_range 多久後回防並重新靜默）
var _despawn_timer := 0.0
## BOSS：低血狂暴已觸發（一次性錨定，脫戰不解除）
var _enraged := false
## BOSS 衝鋒：動畫播完兜底解鎖秒數（Dodge_Forward 實長約 1.0s，
## 兜底設在片長之後＝正常路徑由 animation_finished 解鎖，兜底從不咬人）
const _CHARGE_FALLBACK := 1.3
## BOSS 衝鋒：撞擊補刀冷卻（秒）。防止 0.2s 判定窗把同一玩家打成篩子，
## 也不給無敵滾留「撞完即免傷」的漏洞（窗內每 0.2s 最多一擊）
const _CHARGE_HIT_CD := 0.2
## BOSS 衝鋒：進行中（鎖移動與召喚/旋擊，播 Dodge_Forward 前撲）
var _charge_active := false
## BOSS 衝鋒：剩餘秒數（到點急停）
var _charge_left := 0.0
## BOSS 衝鋒：鎖定的直線方向（起衝瞬間鎖定，中途不拐彎＝可側身躲）
var _charge_dir := Vector3.ZERO
## BOSS 衝鋒：冷卻計時（enter 給短開機冷卻，激戰中由計時器自然轉好）
var _charge_timer := 0.0
## BOSS 衝鋒：撞擊判定累計時間（每 _CHARGE_HIT_CD 做一次正面小扇形判定）
var _charge_hit_wait := 0.0
## BOSS 衝鋒：被撞對象（撞傷記帳用，跨玩家不共享補刀冷卻）
var _charge_hit_target: Node3D = null
## BOSS 衝鋒：對同一目標的上次撞傷真實 ms（冷卻帳）
var _charge_hit_msec := {}


## 場上存活敵數（含分批佇列）。用 GameManager 正式帳本，
## 不用群組計數（群組含屍體與子物理體，iter-21 雷）；queue_free 的
## 殭屍掛 2 秒才扣帳，計數略偏保守正符合「上限」防刷屏用途。
func _field_enemies() -> int:
	return int(GameManager.monsters_alive)


func enter(_event: Variant = null) -> void:
	_home = char.global_position
	_pick_patrol()
	_atk_timer = 0.0
	_cast_timer = 0.0
	_summon_timer = summon_interval * 0.6
	_swing_active = false
	# 衝鋒：開機短冷卻（進場不立即衝），並清撞擊帳。注意不清 _charge_active
	# ——Main state 是本 BOSS 唯一行為狀態，enter 只在新局/讀檔重建時跑
	_charge_timer = 3.0
	_charge_active = false
	_charge_hit_msec.clear()
	# 注意：不在此重置 _aroused/_roar_done——讀檔回到已激戰的戰場不該重新怒吼；
	# 每局新局是新的 State 節點實例，預設值就是未激活。
	if kind == Kind.BOSS and boss_patrol_radius > 0.0:
		# 未激活/回防巡場用王座前小半徑，不用通用巡邏半徑
		patrol_radius = boss_patrol_radius


func update(delta: float) -> void:
	var m := char as MonsterAI
	_tick_spawn_anims()
	_atk_timer -= delta
	_cast_timer -= delta
	m.regen_mana(3.0, delta)
	if kind == Kind.BOSS:
		# 衝鋒冷卻與激戰解鎖同訊號源（_atk_timer 只在已激活接戰時才 -=delta），
		# 脫戰回防不充電
		if _charge_timer > 0.0:
			_charge_timer = maxf(0.0, _charge_timer - delta)
		# 召喚體延遲落地：動畫播到一半才生成（呼叫向下，不经 find_target）
		if not _summon_pending.is_empty():
			_summon_due -= delta
			if _summon_due <= 0.0:
				_release_summons(m)
		var target := m.find_target()
		if not _aroused:
			# 未激活：玩家進入 boss_activate_range 才怒吼開戰。
			# 用大於一般 sight_range 的專屬距離，AI 才不會提前脫位追擊。
			# 截圖驗收專用旁路（ScreenshotMode）：AI 的 update 跑在物理
			# 幀、排在玩家 move_and_slide 之前，find_target 看到的是玩家
			# 「上一物理幀」位置（場景切換瞬間還在舊場景出生點，距離
			# 數百米）——怒吼永不觸發。設了 _force_target 就直接認領。
			# 正常遊戲不設此欄位，行為不變
			if _force_target != null and is_instance_valid(_force_target):
				target = _force_target
			if target != null \
					and m.global_position.distance_to(target.global_position) <= boss_activate_range:
				_aroused = true
				if not _roar_done:
					_roar_done = true
					_play_roar(m)
			else:
				m.target = null
				_patrol(m, delta)
				return
		# 已激活：進入视野才接戰；在视野外（激活圈與视野圈之間）持續 5 秒
		# → 脱戰回防、重新靜默巡場
		if target != null and m.global_position.distance_to(target.global_position) <= sight_range:
			_despawn_timer = 0.0
			m.target = target
			_boss_fight(m, target, delta)
		else:
			_despawn_timer += delta
			if _despawn_timer >= 5.0:
				_aroused = false
				_summon_timer = summon_interval * 0.6
				_home = m.global_position
				_pick_patrol()
			m.target = null
			_patrol(m, delta)
		return
	var target := m.find_target()
	if target != null and m.global_position.distance_to(target.global_position) <= sight_range:
		m.target = target
		if kind == Kind.WARRIOR:
			_chase_melee(m, target, delta)
		else:
			_kite_cast(m, target, delta)
	else:
		m.target = null
		_patrol(m, delta)


## 動畫播完回調（CharacterBase 轉發）：BOSS 旋擊/召喚結束才解鎖下一步
func on_anim_finished() -> void:
	if kind != Kind.BOSS:
		return
	# 衝鋒收尾（幂等——_end_charge 自己判 _charge_active，非衝鋒態直接返回；
	# char 已釋放時 is_instance_valid 擋下）。型別一律不 here 轉：
	# --script 測試模式 class_name 不在全域命名空間，`is MonsterAI`
	# 對怪物實例恆 false（headless／實機行為分叉的雷，iter-25 同款）
	_end_charge(get("char"))
	if _swing_active:
		_swing_active = false
		_atk_timer = boss_attack_cooldown
	elif _summon_active:
		_summon_active = false


func _boss_fight(m: MonsterAI, target: Node3D, delta: float) -> void:
	_check_enrage(m)
	if _charge_active:
		_update_charge(m, delta)
		return
	if _swing_active or _summon_active:
		# 旋擊／召喚中：站定（判定與召喚體由延遲佇列觸發）
		m.velocity.x = 0.0
		m.velocity.z = 0.0
		if _summon_active:
			_summon_due -= delta
			if _summon_due <= 0.0:
				_release_summons(m)
		return
	_summon_timer -= delta
	if _summon_timer <= 0.0 and m.hp > 0.0:
		_summon_timer = summon_interval
		_begin_summon(m)
	var to := target.global_position - m.global_position
	to.y = 0
	var dist := to.length()
	if dist > attack_range:
		var dir := to.normalized()
		# 衝鋒補位（close-gap）：玩家拉到 charge_range 外風筝且旋擊打不到人
		# → 鎖向直線前撲。放在 chase 分支＝只有「追不上」才開，近身混戰
		# （dist ≤ charge_range）永不插隊旋擊節奏
		if dist >= charge_range and _charge_timer <= 0.0:
			_begin_charge(m, dir)
			return
		m.velocity.x = dir.x * m.stats.run_speed * m.speed_scale()
		m.velocity.z = dir.z * m.stats.run_speed * m.speed_scale()
		m.face_direction(dir, delta)
		m.play_state(&"Run", true)
	else:
		m.velocity.x = 0.0
		m.velocity.z = 0.0
		m.face_direction(to, delta, 10.0)
		if _atk_timer <= 0.0:
			_swing_active = true
			# 大範圍旋擊：先指定片段再進 Attack（play_state 讀到覆蓋片段），
			# 360 度長判定窗（animation 2.4s，命中窗 0.7s 起）
			if m.has_method("play_state_named"):
				m.call("play_state_named", boss_attack_anim)
			m.play_state(&"Attack")
			# BOSS 旋擊呼嘯：比小怪重（-6dB）、pitch 更低沉（0.7-0.8），
			# 聽聲音就能分辨「大範圍旋擊來了」
			Sfx.play_at(&"sword_whoosh", m.global_position, -6.0,
					randf_range(0.7, 0.8))
			m.schedule_melee_sweep(0.7, m.melee_damage(), 3.0, PI)
			# 動畫時長兜底：即使 animation_finished 沒到，也按時間解鎖
			_atk_timer = boss_attack_cooldown + 2.4


## BOSS 衝鋒（第一段）：鎖向起衝。方向起衝瞬間鎖死——中途不拐彎，
## 玩家側身/翻滾可躲（可讀性＝公平性）。Dodge_Forward 前撲片段的同時
## 用 anim_override 佔住 Attack 槽（同召喚手法，播完回 Run 不受污染）。
func _begin_charge(m: MonsterAI, dir: Vector3) -> void:
	_charge_active = true
	_charge_left = charge_duration
	_charge_dir = Vector3(dir.x, 0.0, dir.z).normalized()
	_charge_hit_wait = 0.0
	_charge_hit_target = null
	_charge_timer = charge_cooldown
	if m.has_method("play_state_named"):
		m.call("play_state_named", boss_charge_anim)
		m.anim_override[&"Attack"] = boss_attack_anim
	m.velocity.x = _charge_dir.x * charge_speed
	m.velocity.z = _charge_dir.z * charge_speed
	# 衝鋒呼嘯：比旋擊更尖（pitch 1.15）＋鏡頭微震——聽覺＋視覺預警，
	# 玩家「聽到尖嘯就知道要側躲」
	Sfx.play_at(&"sword_whoosh", m.global_position, -5.0, 1.15)
	CameraShake.add_shake(0.18, 0.3)
	# 兜底：animation_finished 沒到也在片長後解鎖（見 _CHARGE_FALLBACK 註）
	_atk_timer = maxf(_atk_timer, _CHARGE_FALLBACK)


## BOSS 衝鋒（進行中）：每物理幀沿鎖定方向直線衝刺＋按節奏做正面小扇形
## 撞擊判定。撞中玩家不立即停止——前撲慣性帶著穿过去，玩家仍可閃第二拍。
func _update_charge(m: MonsterAI, delta: float) -> void:
	m.velocity.x = _charge_dir.x * charge_speed
	m.velocity.z = _charge_dir.z * charge_speed
	m.rotation.y = atan2(_charge_dir.x, _charge_dir.z)
	_charge_left -= delta
	_charge_hit_wait -= delta
	if _charge_hit_wait <= 0.0:
		_charge_hit_wait = _CHARGE_HIT_CD
		# 正面 100° 小扇形、2.2m 觸及：判定跟著 BOSS 前移，玩家站樁必中、
		# 側躲必避。風筝局玩家多在遠處，掃不到人＝正常（miss 就是 miss）
		var hits := CombatSystem.melee_sweep(get_tree(), m, _charge_dir,
				2.2, cos(deg_to_rad(50.0)), CombatSystem.FACTION_PLAYER, 0.0)
		if not hits.is_empty():
			# 撞傷由這裡直接結算（不走 melee_sweep 的 damage 參數）：
			# 撞飛（knockback）會把玩家拉出扇形，後拍自然掃不到＝免連打；
			# 另外用真實 ms 冷卻兜底「玩家貼著不飛」的場景——同一目標
			# _CHARGE_HIT_CD 內只吃一擊，換目標（多玩家）不共享冷卻
			for h in hits:
				var box := h as Hurtbox
				if box == null or box.invincible:
					continue
				var victim: Node = box.owner_char if box.owner_char != null else box
				if victim != _charge_hit_target:
					_charge_hit_target = victim as Node3D
					_charge_hit_msec.clear()
				var now_ms := Time.get_ticks_msec()
				var last_ms: int = int(_charge_hit_msec.get(victim, -1000000))
				if now_ms - last_ms < _CHARGE_HIT_CD * 1000:
					continue
				_charge_hit_msec[victim] = now_ms
				if victim != null and victim.has_method("take_damage"):
					victim.call("take_damage",
							m.melee_damage() * charge_damage_mult, m)
			CameraShake.add_shake(0.3, 0.25)
	if _charge_left <= 0.0:
		_end_charge(m)


## BOSS 衝鋒收尾（幂等：動畫回調、到點、兜底誰先到都行）：急停＋
## 姿勢交還 Run＋旋擊冷卻補一段「收招硬直」，玩家有反打窗口。
## 若收尾時 AI 已被撞擊判定切進 Hit（take_damage → 狀態機轉 Hit），
## 補 transition 回 Main：Main 是唯一行為狀態，卡在 Hit 就再也不衝。
## （實測：站樁玩家必被撞到，動畫回調在 Hit 狀態觸發，不收這個尾
## 第二發衝鋒永遠不會開——slam_test phase 4 鎖定期後二次觸發斷言抓出）
## 參數用 untyped：--script 測試模式 class_name 不在全域命名空間，
## `x as MonsterAI` 對怪物實例轉出 null（iter-25 雷），duck-typing 直用
func _end_charge(m) -> void:
	if not _charge_active:
		return
	_charge_active = false
	if m == null or not is_instance_valid(m):
		return
	m.velocity.x = 0.0
	m.velocity.z = 0.0
	if m.machine != null and m.machine.current != null \
			and StringName(String(m.machine.current.name)) == &"Hit":
		m.machine.transition(&"Main")
	m.play_state(&"Run", true)
	_atk_timer = maxf(_atk_timer, 0.5)


## BOSS 低血狂暴（一次性）：跌破閾值立刻怒吼開戰（即便還在脱戰倒數）＋
## 旋擊與召喚冷卻縮短。_enraged 錨定：脫戰回防再激戰不會再怒吼一次。
func _check_enrage(m: MonsterAI) -> void:
	if _enraged or m.hp <= 0.0:
		return
	# max_hp 要從資料驅動 resources 取（CharacterBase 只留 hp，iter-9 規則）
	var stats := m.stats
	if stats == null:
		return
	var threshold: float = stats.max_hp * boss_enrage_frac
	if threshold <= 0.0 or m.hp > threshold:
		return
	_enraged = true
	boss_attack_cooldown = maxf(1.6, boss_attack_cooldown * 0.6)
	summon_interval = maxf(summon_interval_min, summon_interval * 0.6)
	if not _aroused:
		_aroused = true
	if not _roar_done:
		_roar_done = true
		_play_roar(m)


## BOSS 召喚（第一段）：播 Summon 動畫＋音效，召喚體先暫存，
## 動畫進行 0.8s 後才落地（_release_summons）。測試可直接呼叫本函數。
func _begin_summon(m: MonsterAI) -> bool:
	if summon_scene == null:
		return false
	# 存活上限防刷屏（僅狂暴後生效——未狂暴照常召喚）：場上怪（含分批佇列）
	# 已達上限就站著不召喚。回傳 true＝被擋（舊呼叫者忽略返回值不受影響）
	if _enraged and _field_enemies() >= summon_cap:
		return true
	_summon_active = true
	_summon_due = 0.8
	_summon_pending.clear()
	for i in summon_count:
		var s := summon_scene.instantiate()
		if s == null:
			continue
		var ang := randf() * TAU
		var d := randf_range(1.6, 2.6)
		var pos := m.global_position + Vector3(cos(ang) * d, 0.1, sin(ang) * d)
		pos.x = clampf(pos.x, -6.5, 6.5)
		pos.z = clampf(pos.z, -6.5, 6.5)
		_summon_pending.append({"node": s, "pos": pos})
	# 召喚動畫：覆寫 Idle 槽位（追擊/受擊覆寫 Attack 不受影響，回 Idle 時
	# 自動切回）。play_state_named 順帶覆寫了 Attack，立即還原旋擊片段。
	if m.has_method("play_state_named"):
		m.call("play_state_named", boss_summon_anim)
		m.anim_override[&"Attack"] = boss_attack_anim
	if m.anim != null and m.anim.has_animation(boss_summon_anim):
		m.anim.play(boss_summon_anim, -0.1, Animation.LOOP_NONE)
	Sfx.play_at(&"boss_summon", m.global_position, -2.0)
	# 兜底：動畫事件沒到也在 3 秒後解鎖（ Summon 動畫約 2.4s）
	_atk_timer = _SUMMON_FALLBACK
	return false


## 召喚體出場動畫輪詢：anim 由 ModelHost call_deferred 掛入，落地當幀拿不到；
## 輪詢到就播 Spawn_Ground_Skeletons 一次（下幀起狀態機 play_state 接管，
## 破土姿勢至少佔一幀＋特效同期落地）。
func _tick_spawn_anims() -> void:
	var i := _anim_wait.size()
	while i > 0:
		i -= 1
		var s = _anim_wait[i]
		if s == null or not is_instance_valid(s):
			_anim_wait.remove_at(i)
			continue
		var cb := s as CharacterBase
		if cb == null:
			_anim_wait.remove_at(i)
			continue
		if cb.anim != null:
			if cb.anim.has_animation(SUMMON_SPAWN_ANIM):
				cb.anim.play(SUMMON_SPAWN_ANIM, -0.1, Animation.LOOP_NONE)
			_anim_wait.remove_at(i)


## 召喚體落地：走正式 register 路計入總數。落地瞬間疊地面塵爆貼花，
## 並用 Spawn_Ground_Skeletons（破土爬出）取代站立動畫出場，
## 避免召喚體「憑空站出來」（下輪法陣貼花的基礎）。
func _release_summons(_m: MonsterAI) -> void:
	_summon_due = _SUMMON_FALLBACK
	var scene_root := _m.get_parent()
	var fx_scene := load(SUMMON_BURST_FX) as PackedScene
	if fx_scene == null:
		push_warning("SummonBurst.tscn 載入失敗")
	# 每個 pending 都生成一個特效，必須放在 s 有效性檢查「之前」——
	# 放迴圈下方的話任何一個 s 無效就整個漏掉（實測只剩 1 個）
	for e in _summon_pending:
		if fx_scene != null:
			var fx := fx_scene.instantiate() as Node3D
			if fx != null:
				# 先進樹再設 global_position（未進樹讀變換報
				# !is_inside_tree()，同 Sfx 的 iter-10 雷）
				scene_root.add_child(fx)
				var fx_pos: Vector3 = e["pos"] + Vector3(0, 0.12, 0)
				fx.set("global_position", fx_pos)
		var s: Node = e["node"]
		if s == null or not is_instance_valid(s):
			continue
		s.position = e["pos"]
		# ★ 章在進樹前蓋（同 SpawnSystem._spawn 的注釋：換場 exit 回呼順序）
		GameManager.stamp_monster(s)
		scene_root.add_child(s)
		GameManager.register_monster(s)
		# 出場動畫：ModelHost 是 call_deferred 掛模型，本幀 anim 還是 null，
		# 放進 _anim_wait，等 update() 每幀輪詢到 anim 就緒播一次破土動畫。
		if s is CharacterBase:
			_anim_wait.append(s)
	_summon_pending.clear()


## 相容舊測試路徑：立即召喚（不等動畫）。
## 回傳本次實際排進佇列的召喚體數——boss_test 拿它與 hostile_monster 增量對帳，
## 不依賴 queue_free 時機（同幀內舊怪仍留在群組會干擾計數）。
func _summon(m: MonsterAI) -> int:
	_begin_summon(m)
	var n := _summon_pending.size()
	_release_summons(m)
	return n


func _pick_patrol() -> void:
	var ang := randf() * TAU
	_patrol_target = _home + Vector3(cos(ang), 0, sin(ang)) * patrol_radius * randf_range(0.4, 1.0)
	_wait = randf_range(1.0, 2.5)


func _patrol(m: MonsterAI, delta: float) -> void:
	_wait -= delta
	var to := _patrol_target - m.global_position
	to.y = 0
	if _wait <= 0.0 or to.length() < 0.4:
		_pick_patrol()
		m.velocity.x = 0.0
		m.velocity.z = 0.0
		m.play_state(&"Idle", true)
		return
	var dir := to.normalized()
	m.velocity.x = dir.x * m.stats.move_speed * 0.55 * m.speed_scale()
	m.velocity.z = dir.z * m.stats.move_speed * 0.55 * m.speed_scale()
	m.face_direction(dir, delta)
	m.play_state(&"Move", true)


func _chase_melee(m: MonsterAI, target: Node3D, delta: float) -> void:
	var to := target.global_position - m.global_position
	to.y = 0
	var dist := to.length()
	if dist > attack_range:
		var dir := to.normalized()
		m.velocity.x = dir.x * m.stats.run_speed * m.speed_scale()
		m.velocity.z = dir.z * m.stats.run_speed * m.speed_scale()
		m.face_direction(dir, delta)
		m.play_state(&"Run", true)
	else:
		m.velocity.x = 0.0
		m.velocity.z = 0.0
		m.face_direction(to, delta, 12.0)
		if _atk_timer <= 0.0:
			_atk_timer = attack_cooldown
			m.play_state(&"Attack")
			# 揮擊呼嘯：怪出招有聲音預警，玩家能聽聲反應（閃避窗口）。
			# 3D 定位、比玩家揮劍輕（-10dB）、隨機 pitch 去機械感
			Sfx.play_at(&"sword_whoosh", m.global_position, -10.0,
					randf_range(0.85, 1.0))
			m.schedule_melee_sweep(attack_cooldown * 0.45, m.melee_damage())


func _kite_cast(m: MonsterAI, target: Node3D, delta: float) -> void:
	var to := target.global_position - m.global_position
	to.y = 0
	var dist := to.length()
	if dist > mage_keep_distance + 1.0:
		var dir := to.normalized()
		m.velocity.x = dir.x * m.stats.run_speed * m.speed_scale()
		m.velocity.z = dir.z * m.stats.run_speed * m.speed_scale()
		m.face_direction(dir, delta)
		m.play_state(&"Run", true)
	elif dist < mage_keep_distance - 1.0:
		var away := (-to).normalized()
		m.velocity.x = away.x * m.stats.move_speed * m.speed_scale()
		m.velocity.z = away.z * m.stats.move_speed * m.speed_scale()
		m.face_direction(to, delta, 8.0)
		m.play_state(&"Move", true)
	else:
		m.velocity.x = 0.0
		m.velocity.z = 0.0
		m.face_direction(to, delta, 10.0)
		if _cast_timer <= 0.0 and m.mana >= m.cast_cost():
			_cast_timer = 2.6
			m.cast_projectile(target)
