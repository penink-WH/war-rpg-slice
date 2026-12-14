extends State
## 骷髏兵 AI：巡邏 -> 追擊 -> 近戰攻擊 -> 受擊 -> 死亡。
## 由 MonsterAI（父級控制節點）餵給本狀態 target 資訊。
## kind=BOSS 為將領：大範圍旋擊（動畫播完才進冷卻）＋ 週期召喚骷髏兵。

enum Kind { WARRIOR, MAGE, BOSS }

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
## BOSS：召喚用的骷髅兵場景（.tscn 由 SpawnSystem 注入，避免場景互相引用）
@export var summon_scene: PackedScene

var _home := Vector3.ZERO
var _patrol_target := Vector3.ZERO
var _wait := 0.0
var _atk_timer := 0.0
var _cast_timer := 0.0
var _summon_timer := 0.0
var _swing_active := false


func enter(_event: Variant = null) -> void:
	_home = char.global_position
	_pick_patrol()
	_atk_timer = 0.0
	_cast_timer = 0.0
	_summon_timer = summon_interval * 0.6
	_swing_active = false


func update(delta: float) -> void:
	var m := char as MonsterAI
	_atk_timer -= delta
	_cast_timer -= delta
	m.regen_mana(3.0, delta)
	var target := m.find_target()
	if target != null and m.global_position.distance_to(target.global_position) <= sight_range:
		m.target = target
		if kind == Kind.WARRIOR:
			_chase_melee(m, target, delta)
		elif kind == Kind.BOSS:
			_boss_fight(m, target, delta)
		else:
			_kite_cast(m, target, delta)
	else:
		m.target = null
		_patrol(m, delta)


## 動畫播完回調（CharacterBase 轉發）：BOSS 旋擊結束才允許下次攻擊
func on_anim_finished() -> void:
	if kind == Kind.BOSS and _swing_active:
		_swing_active = false
		_atk_timer = boss_attack_cooldown


func _boss_fight(m: MonsterAI, target: Node3D, delta: float) -> void:
	_summon_timer -= delta
	if _summon_timer <= 0.0 and m.hp > 0.0:
		_summon_timer = summon_interval
		_summon(m)
	if _swing_active:
		# 旋擊中：站定揮砍（判定由 schedule_melee_sweep 延遲觸發）
		m.velocity.x = 0.0
		m.velocity.z = 0.0
		return
	var to := target.global_position - m.global_position
	to.y = 0
	var dist := to.length()
	if dist > attack_range:
		var dir := to.normalized()
		m.velocity.x = dir.x * m.stats.run_speed
		m.velocity.z = dir.z * m.stats.run_speed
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
			m.schedule_melee_sweep(0.7, m.melee_damage(), 3.0, PI)
			# 動畫時長兜底：即使 animation_finished 沒到，也按時間解鎖
			_atk_timer = boss_attack_cooldown + 2.4


## BOSS 召喚：在附近生成骷髏兵並走正式 register 路計入總數
func _summon(m: MonsterAI) -> void:
	if summon_scene == null:
		return
	Sfx.play_at(&"boss_summon", m.global_position, -2.0)
	for i in summon_count:
		var s := summon_scene.instantiate()
		if s == null:
			continue
		var ang := randf() * TAU
		var d := randf_range(1.6, 2.6)
		var pos := m.global_position + Vector3(cos(ang) * d, 0.1, sin(ang) * d)
		pos.x = clampf(pos.x, -6.5, 6.5)
		pos.z = clampf(pos.z, -6.5, 6.5)
		s.position = pos
		m.get_parent().add_child(s)
		GameManager.register_monster(s)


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
	m.velocity.x = dir.x * m.stats.move_speed * 0.55
	m.velocity.z = dir.z * m.stats.move_speed * 0.55
	m.face_direction(dir, delta)
	m.play_state(&"Move", true)


func _chase_melee(m: MonsterAI, target: Node3D, delta: float) -> void:
	var to := target.global_position - m.global_position
	to.y = 0
	var dist := to.length()
	if dist > attack_range:
		var dir := to.normalized()
		m.velocity.x = dir.x * m.stats.run_speed
		m.velocity.z = dir.z * m.stats.run_speed
		m.face_direction(dir, delta)
		m.play_state(&"Run", true)
	else:
		m.velocity.x = 0.0
		m.velocity.z = 0.0
		m.face_direction(to, delta, 12.0)
		if _atk_timer <= 0.0:
			_atk_timer = attack_cooldown
			m.play_state(&"Attack")
			m.schedule_melee_sweep(attack_cooldown * 0.45, m.melee_damage())


func _kite_cast(m: MonsterAI, target: Node3D, delta: float) -> void:
	var to := target.global_position - m.global_position
	to.y = 0
	var dist := to.length()
	if dist > mage_keep_distance + 1.0:
		var dir := to.normalized()
		m.velocity.x = dir.x * m.stats.run_speed
		m.velocity.z = dir.z * m.stats.run_speed
		m.face_direction(dir, delta)
		m.play_state(&"Run", true)
	elif dist < mage_keep_distance - 1.0:
		var away := (-to).normalized()
		m.velocity.x = away.x * m.stats.move_speed
		m.velocity.z = away.z * m.stats.move_speed
		m.face_direction(to, delta, 8.0)
		m.play_state(&"Move", true)
	else:
		m.velocity.x = 0.0
		m.velocity.z = 0.0
		m.face_direction(to, delta, 10.0)
		if _cast_timer <= 0.0 and m.mana >= m.cast_cost():
			_cast_timer = 2.6
			m.cast_projectile(target)
