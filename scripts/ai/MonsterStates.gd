extends State
## 骷髏兵 AI：巡邏 -> 追擊 -> 近戰攻擊 -> 受擊 -> 死亡。
## 由 MonsterAI（父級控制節點）餵給本狀態 target 資訊。

enum Kind { WARRIOR, MAGE }

@export var kind: int = Kind.WARRIOR
@export var patrol_radius := 2.5
@export var sight_range := 8.0
@export var attack_range := 1.4
@export var mage_keep_distance := 5.0
@export var attack_cooldown := 1.8

var _home := Vector3.ZERO
var _patrol_target := Vector3.ZERO
var _wait := 0.0
var _atk_timer := 0.0
var _cast_timer := 0.0


func enter(_event: Variant = null) -> void:
	_home = char.global_position
	_pick_patrol()
	_atk_timer = 0.0
	_cast_timer = 0.0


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
		else:
			_kite_cast(m, target, delta)
	else:
		m.target = null
		_patrol(m, delta)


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
