extends State
## 疾影斩（iter-41 dash 型）：沿面向（或輸入方向）快速衝刺 dash_distance，
## 衝刺起點即對路徑長方形（寬 1.6m、長 dash_distance）內的敵人結算
## damage × damage_mult 一次。全程無敵同閃避（位移技的保命契約）。
## 判定在起點一次結算（非逐幀）：路徑長方形靜態、測試可確定，
## 逐幀掃會讓「站在路徑外側被擦到」變成非確定行為。

var _timer := 0.0
var _duration := 0.4
var _impulse := Vector3.ZERO
var _ab: AbilityData = null
const HALF_WIDTH := 0.8
const AbilityFx := preload("res://scripts/fx/AbilityFx.gd")


func enter(_event: Variant = null) -> void:
	_timer = 0.0
	var p := char as PlayerController
	# ★ enter 快照（紀律同 PlayerCastState）：不逐次讀玩家欄位。
	_ab = p.pending_ability
	var ab: AbilityData = _ab
	var dist: float = ab.dash_distance if ab != null else 5.0
	_duration = maxf(0.25, dist / 14.0)
	var dir := p.input_dir
	if dir.length_squared() < 0.01:
		var fwd := Vector3(p.global_transform.basis.z)
		dir = Vector3(fwd.x, 0, fwd.z)
	dir = Vector3(dir.x, 0, dir.z)
	if dir.length_squared() < 0.001:
		dir = Vector3(0, 0, 1)
	dir = dir.normalized()
	_impulse = dir * (dist / _duration)
	p.face_direction(dir, 0.1, 30.0)
	if p.anim != null and ab != null and ab.anim_name != &"" \
			and p.anim.has_animation(ab.anim_name):
		p.anim.play(ab.anim_name, -0.1, Animation.LOOP_NONE)
	else:
		char.play_state(&"Attack")
	if p.hurtbox != null:
		p.hurtbox.set_invincible(true)
	Sfx.play_at(&"dodge", p.global_position, -5.0)
	Sfx.play_at(&"sword_whoosh", p.global_position, -7.0, 1.2)
	# 起步：腳邊塵土＋青白刀光；衝刺終點再補一道
	var yaw := atan2(dir.x, dir.z)
	AbilityFx.dust(char.get_tree(), p.global_position)
	AbilityFx.slash_arc(char.get_tree(), p.global_position, yaw, 2.3,
		Color(0.68, 0.9, 1.0), -0.75, 0.3)
	AbilityFx.flash(char.get_tree(), p.global_position + Vector3(0, 1.0, 0),
		Color(0.62, 0.86, 1.0), 0.55, 4.0)
	var trails := char.get_node_or_null("/root/AfterImageTrails")
	if trails != null:
		trails.start()
	_resolve_path(dir, dist, p)


## 路徑長方形判定：起點沿 dir 長 dist、寬 2×HALF_WIDTH。
## 傷害走 CombatSystem.deal_skill_damage 總線（乘攻擊加成，與斬擊同規則）。
func _resolve_path(dir: Vector3, dist: float, p: PlayerController) -> void:
	# ★ 讀 enter 快照 _ab（不逐次讀 p.pending_ability，快照紀律同 CastState）
	var ab: AbilityData = _ab
	if ab == null:
		return
	var dmg := ab.damage * ab.damage_mult
	var origin := p.global_position
	var hits := 0
	for hb in char.get_tree().get_nodes_in_group("hurtbox_monster"):
		if not hb is Hurtbox or not is_instance_valid(hb):
			continue
		var box := hb as Hurtbox
		if box.invincible:
			continue
		var to := box.global_position - origin
		to.y = 0.0
		var along := to.dot(dir)
		if along < -HALF_WIDTH or along > dist + HALF_WIDTH:
			continue
		if absf(to.cross(dir).y) > HALF_WIDTH:
			continue
		CombatSystem.deal_skill_damage(char.get_tree(), box, dmg, p)
		hits += 1
	if hits > 0:
		FxHelper.spawn_hit_spark(char.get_tree(),
			origin + dir * (dist * 0.5) + Vector3(0, 1.0, 0))


func update(delta: float) -> void:
	_timer += delta
	var p := char as PlayerController
	p.velocity.x = _impulse.x
	p.velocity.z = _impulse.z
	if _timer >= _duration:
		AbilityFx.slash_arc(char.get_tree(), p.global_position,
			atan2(_impulse.x, _impulse.z), 2.2, Color(0.8, 0.94, 1.0), 0.7, 0.26)
		machine.transition(&"Move")


func exit() -> void:
	var p := char as PlayerController
	if p.hurtbox != null:
		p.hurtbox.set_invincible(false)
	var trails := char.get_node_or_null("/root/AfterImageTrails")
	if trails != null:
		trails.stop()
	p.pending_ability = null
