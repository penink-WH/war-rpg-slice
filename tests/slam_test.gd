extends Node
## iter-28 BOSS 衝鋒技能驗證（以場景子節點執行，由 tests/slam_probe.gd 啟動）：
## 1. 玩家在 charge_range 外且冷卻好 → 走「正式觸發路徑」自然 _begin_charge
## 2. 撞擊傷害落地：BOSS 衝進玩家 → hp 下降、倍率＝charge_damage_mult
## 3. 收尾：到點急停、確實前進、charge 冷卻進入倒數
## 4. 冷卻鎖定期內玩家留在風筝位 → 不准二次衝鋒
##
## ★ 空場＝「殺小怪留 BOSS」而非「搬走」或「清空場」（本測試卡死 19h 的
##   根因修復，三条路都實測過）：
##   - clear_world_entities 連 BOSS 一起 queue_free → 引用變 freed、
##     previously freed 每幀噴錯刷爆 log、協程永不結束＝無聲掛 19 小時。
##   - 把怪搬 500m 高空＝自由落體 velocity 爆衝，沿碰撞链把 BOSS 拖到
##     y=-1300 → 脫戰清場 → 同樣 freed。
##   - 怪留原地 collision_layer=0＋freeze（roar/enrage 探針範式）會擋住
##     chase 路徑（BOSS 追不到人，1500 幀不起衝）。
##   正解：hp=0 走正式死亡鏈移除小怪（MonsterDieState._exit_tree 只認
##   hp≤0 摘群組，不會誤摘 BOSS）。GameManager._check_victory 要
##   monsters_alive≤0 **且** relics 群組清空才判 WIN，聖物留場 → 永不自勝。
##   之後唯一會死的就是 BOSS 自己（撞擊打不死站樁鎖血的玩家）。
## ★ 跨幀引用每幀先验 is_instance_valid，失效立即 _fail+quit。
## ★ 佈位用錨點常量（場心淨地）而非 BOSS 當前位置：BOSS 巡場可能站在
##   半高斷牆（半徑 4m）碰撞體上，chase 沿牆滑 700m 永不進 charge_range。
## 計時慣例：相位等待用物理幀（iter-25 雷）；不 await；_force_target 認領
## 玩家（同 roar 探針，跳過 find_target 的「上一物理幀」時序坑）。

var _frames := 0
var _phase := 0
var _boss_ref: Node = null
var _st_ref: Node = null
var _player: Node = null
var _charge_start := Vector3.ZERO
var _expect_dmg := 0.0
var _hp_at_impact := 0.0
var _dmg_seen := false
## 殺小怪相位：0=未開始 1=已下殺令等屍體退場
var _kill_phase := 0
var _kill_frames := 0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS


func _fail(msg: String) -> void:
	print("SLAMTEST FAIL: ", msg)
	get_tree().quit(1)


## 場心淨地錨點（SpawnSystem.boss_pos）
const _ANCHOR := Vector3(0.0, 0.1, -16.0)
## 風筝站樁位：>charge_range(6) 觸發、<boss_activate_range(10) 自然激活
const _STAND := Vector3(7.5, 0.0, 0.0)


## 把場上非 BOSS 怪殺光（一次呼叫、多幀收尾）。只認 MonsterAI 根節點
## （iter-21 雷：群組含怪底下的子物理體）。take_damage 走正式死亡鏈：
## hp→0、Die 狀態、2 秒後 queue_free、GameManager 帳本同步
func _kill_minions() -> void:
	for m in get_tree().get_nodes_in_group("hostile_monster"):
		if m == _boss_ref or not is_instance_valid(m):
			continue
		var scr: Script = m.get_script()
		if scr == null or not String(scr.resource_path).ends_with("MonsterAI.gd"):
			continue
		if m.has_method("take_damage") and float(m.get("hp")) > 0.0:
			m.call("take_damage", 99999.0, _boss_ref)


func _alive_minions() -> int:
	var n := 0
	for m in get_tree().get_nodes_in_group("hostile_monster"):
		if m == _boss_ref or not is_instance_valid(m):
			continue
		var scr: Script = m.get_script()
		if scr == null or not String(scr.resource_path).ends_with("MonsterAI.gd"):
			continue
		if float(m.get("hp")) > 0.0:
			n += 1
	return n


func _physics_process(_delta: float) -> void:
	_frames += 1
	match _phase:
		0:
			# 等 Main 場景 BOSS＋玩家就緒（只認父節點是 Main 的：主選單下的
			# 展示 BOSS/玩家不算——同 enrage_test 範式）
			if _boss_ref == null or not is_instance_valid(_boss_ref):
				for b in get_tree().get_nodes_in_group("boss_warlord"):
					if b != null and is_instance_valid(b) and b.get_parent().name == "Main":
						_boss_ref = b
						_st_ref = b.get_node_or_null("StateMachine/Main")
						break
			if _player == null or not is_instance_valid(_player):
				for p in get_tree().get_nodes_in_group("player"):
					if p != null and is_instance_valid(p) and p.get_parent().name == "Main":
						_player = p
						break
			if _boss_ref != null and _st_ref != null and _player != null:
				# 佈位一次：BOSS 釘錨點、玩家釘 +x 7.5m 站樁
				_boss_ref.global_position = _ANCHOR
				_boss_ref.velocity = Vector3.ZERO
				_player.global_position = _ANCHOR + _STAND
				_player.velocity = Vector3.ZERO
				_kill_phase = 0
				_phase = 1
				_frames = 0
			elif _frames > 900:
				_fail("boss/player missing (boss=%s player=%s)" % [_boss_ref, _player])
		1:
			# 空場：殺小怪（多幀：take_damage 切 Hit 0.35s、Die 2s 退場）。
			# 聖物留場 → GameManager 不會自判勝利（_check_victory 要 relics 空）
			if _boss_ref == null or not is_instance_valid(_boss_ref) \
					or _st_ref == null or not is_instance_valid(_st_ref) \
					or _player == null or not is_instance_valid(_player):
				_fail("node freed during cleanup (f=%d)" % _frames)
				return
			if _kill_phase == 0:
				# ★ 防 BOSS 在清場相位才召喚（_summon_timer 開機 7.2s；無頭開機
				#   較慢時召喚落在這裡，新出的 2 隻小怪就永遠留在場上→
				#   "minions never cleared (2 alive)" 偽失敗，2026-12-18 實測）。
				_st_ref.set("_summon_timer", 999.0)
				_kill_minions()
				_kill_phase = 1
				_kill_frames = 0
			else:
				# 已排入佇列/詠唱中的召喚仍會落地：清場相位每幀補殺。
				_kill_minions()
			_kill_frames += 1
			if _alive_minions() == 0 and _kill_frames > 150:
				# 場上只剩 BOSS。認領玩家＋鎖自然怒吼＋旋擊/召喚鎖 999：
				# BOSS 唯一會開的技能就是衝鋒（計時器每幀 -=delta，永不歸零）
				_st_ref.set("_force_target", _player)
				# ★ _aroused 直接鎖 true：chase 每幀把玩家釘回站樁位＝BOSS
				# 永遠追進不了 attack_range，脫戰倒數（视野外 5s）必把
				# _aroused 翻 false → 巡場漂流 → 永不起衝（實測 f=330 翻臉、
				# f=542 全場被清）。激戰態由測試維持，不是本測驗收項
				_st_ref.set("_aroused", true)
				_st_ref.set("_roar_done", true)
				_st_ref.set("_atk_timer", 999.0)
				_st_ref.set("_summon_timer", 999.0)
				_phase = 2
				_frames = 0
			elif _frames > 900:
				_fail("minions never cleared (%d alive)" % _alive_minions())
		2:
			# 等待自然起衝：AI 見玩家（≤10m）→ 激活 → chase 追不上 →
			# _charge_timer（開機 3s）轉好 → chase 分支 dist ≥ charge_range
			# → 自己 _begin_charge（正式觸發路徑，連技能邏輯一起驗收）
			if _boss_ref == null or not is_instance_valid(_boss_ref) \
					or _st_ref == null or not is_instance_valid(_st_ref) \
					or _player == null or not is_instance_valid(_player):
				_fail("node freed during chase (f=%d)" % _frames)
				return
			# 玩家站樁＋鎖血（本測驗衝鋒，BOSS 普通攻擊不該把人打死——
			# 實測 hp 歸零 → 脫戰清場 → 引用失效）
			_player.global_position = _ANCHOR + _STAND
			_player.velocity = Vector3.ZERO
			_player.hp = 100.0
			# ★ BOSS 釘 y＋鎖垂直速度：本專案物理是 60Hz「假設真實秒」
			# （project.godot physics/common/physics_ticks_per_second=60），
			# headless 實跑 ~125Hz → 重力被放大 ~2 倍：任何跳動/擊飛/微小
			# 踏空都被放大成自由落體（實測 BOSS chase 中 y 一路 -75→-1169）。
			# 本測只驗水平衝鋒：釘 y＝水平化測試檯
			if absf(_boss_ref.global_position.y - _ANCHOR.y) > 0.2:
				_boss_ref.global_position = Vector3(_boss_ref.global_position.x,
						_ANCHOR.y, _boss_ref.global_position.z)
			_boss_ref.velocity.y = 0.0
			# ★ 每幀重設激戰態：BOSS 每幀自己跑 update，任何一幀判定脫戰
			# （视野外 5s 倒數）就翻臉巡場漂流，漂流中永不起衝（實測
			# f=330 aroused 翻 false）。激戰態維持不是本測驗收項
			_st_ref.set("_aroused", true)
			# ★ 盯死「近身停步」：_boss_fight 只在 dist > attack_range(2.4)
			# 才前進，站進 2.4m 就永久站樁（實測 d 卡 2.38、timer 歸零、
			# 永不起衝）。測檁設計＝玩家站在 charge_range 外＝BOSS 追不到的
			# 風筝位：只要 dist ≤ charge_range 就把玩家沿「BOSS→玩家」方向
			# 外推到 charge_range×1.35（8.1m）。注意方向必須跟著 BOSS 走：
			# 固定座標站樁會在 BOSS 前進後變成「站在身後」，chase 方向反轉、
			# 衝鋒背道而馳。外推後 dist 恆 ≥ 8.1 > charge_range(6) >
			# attack_range(2.4) → chase 分支每幀有效，計時好即自然起衝
			var bd: float = _player.global_position.distance_to(_boss_ref.global_position)
			var cr: float = float(_st_ref.get("charge_range"))
			if bd <= cr:
				var away: Vector3 = (_player.global_position
						- _boss_ref.global_position).normalized()
				if away == Vector3.ZERO:
					away = Vector3.RIGHT
				_player.global_position = _boss_ref.global_position \
						+ away * (cr * 1.35)
			if bool(_st_ref.get("_charge_active")):
				_charge_start = _boss_ref.global_position
				var melee_dmg: float = _boss_ref.call("melee_damage")
				_expect_dmg = melee_dmg * float(_st_ref.get("charge_damage_mult"))
				_hp_at_impact = float(_player.hp)
				_phase = 3
				_frames = 0
			elif _frames > 1500:
				_fail("charge never fired (active=%s timer=%f aroused=%s)" % [
					_st_ref.get("_charge_active"), float(_st_ref.get("_charge_timer")),
					_st_ref.get("_aroused")])
		3:
			# 衝鋒進行中：玩家站樁必中（正面 100° 扇形跟著前移）。knockback
			# 會把人推出扇形，每幀釘回站樁位（同 heal_probe 手法）
			if _boss_ref == null or not is_instance_valid(_boss_ref) \
					or _st_ref == null or not is_instance_valid(_st_ref) \
					or _player == null or not is_instance_valid(_player):
				_fail("node freed during charge (f=%d)" % _frames)
				return
			_player.global_position = _ANCHOR + _STAND
			_player.velocity = Vector3.ZERO
			var hp := float(_player.hp)
			if hp < _hp_at_impact:
				if not _dmg_seen:
					_dmg_seen = true
					var dealt := _hp_at_impact - hp
					# melee_damage 有 ±10% 浮動（16×1.5=24 ±~2）：只驗量級
					if dealt < _expect_dmg * 0.5 or dealt > _expect_dmg * 1.6:
						_fail("impact damage off: dealt=%f expect=%f" % [dealt, _expect_dmg])
						return
			if not bool(_st_ref.get("_charge_active")):
				if not _dmg_seen:
					_fail("charge ended without ever hitting standing player")
					return
				_phase = 4
				_frames = 0
			elif _frames > 400:
				_fail("charge never ended (still active)")
		4:
			if _boss_ref == null or not is_instance_valid(_boss_ref) \
					or _st_ref == null or not is_instance_valid(_st_ref) \
					or _player == null or not is_instance_valid(_player):
				_fail("node freed after charge (f=%d)" % _frames)
				return
			# 收尾斷言：水平確實前進（≥ duration×speed×0.6，撞牆寬容下限）
			var moved: float = Vector2(_boss_ref.global_position.x - _charge_start.x,
					_boss_ref.global_position.z - _charge_start.z).length()
			var want := float(_st_ref.get("charge_duration")) \
					* float(_st_ref.get("charge_speed")) * 0.6
			if moved < want:
				_fail("charge barely moved (%.2f < %.2f)" % [moved, want])
				return
			# 冷卻鎖：剛衝完 _charge_timer ≈ charge_cooldown
			var cd := float(_st_ref.get("charge_cooldown"))
			var timer := float(_st_ref.get("_charge_timer"))
			if timer < cd * 0.6:
				_fail("charge cooldown not armed (timer=%f cd=%f)" % [timer, cd])
				return
			_phase = 5
			_frames = 0
		5:
			# 鎖定期（90 物理幀）內玩家留在風筝位：不准二次衝鋒
			if _boss_ref == null or not is_instance_valid(_boss_ref) \
					or _st_ref == null or not is_instance_valid(_st_ref) \
					or _player == null or not is_instance_valid(_player):
				_fail("node freed during cooldown (f=%d)" % _frames)
				return
			_player.global_position = _ANCHOR + _STAND
			_player.hp = 100.0
			if bool(_st_ref.get("_charge_active")):
				_fail("charged again during cooldown lock")
				return
			if _frames < 90:
				return
			print("SLAMTEST PASS")
			get_tree().quit(0)
