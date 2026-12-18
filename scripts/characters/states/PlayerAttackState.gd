extends State
## 近戰斬擊：動畫 hit_delay 後開啟扇形判定，命中播 VFX

const AbilityFx := preload("res://scripts/fx/AbilityFx.gd")

var _timer := 0.0
var _hit_done := false
var _duration := 0.8


func enter(_event: Variant = null) -> void:
	_timer = 0.0
	_hit_done = false
	var p := char as PlayerController
	var ab := p.pending_ability
	if ab != null:
		char.play_state(&"Attack")
		if ab.anim_name != &"" and p.anim != null and p.anim.has_animation(ab.anim_name):
			p.anim.play(ab.anim_name, -0.1, Animation.LOOP_NONE)
			_duration = p.anim.get_animation(ab.anim_name).length
	else:
		char.play_state(&"Attack")
		_duration = 0.8


func update(delta: float) -> void:
	_timer += delta
	var p := char as PlayerController
	var ab: AbilityData = p.pending_ability
	if ab != null and not _hit_done and _timer >= ab.hit_delay:
		_hit_done = true
		_sweep(ab)
	if _timer >= _duration:
		machine.transition(&"Move")


func _sweep(ab: AbilityData) -> void:
	var p := char as PlayerController
	Sfx.play_at(&"sword_swing", p.global_position, -6.0)
	# whoosh 延後到揮擊中段，與 swing 低頻疊成双层挥剑声
	Sfx.play_at(&"sword_whoosh", p.global_position, -8.0,
		0.75, ab.hit_delay * 0.6)
	var dmg := ab.damage * (p.stats.attack_damage_mult if p.stats else 1.0)
	# 彎月刀光：跟著角色面向（模型 +Z）掃出，讓每一下斬擊都看得見
	var reach := maxf(ab.range_m, 1.9)
	AbilityFx.slash_arc(char.get_tree(), p.global_position, p.rotation.y,
		reach * 0.95, Color(1.0, 0.93, 0.78), -0.6, 0.26)
	var hits := CombatSystem.melee_sweep(
		char.get_tree(), p, Vector3(p.global_transform.basis.z.x, 0, p.global_transform.basis.z.z),
		ab.range_m, cos(deg_to_rad(70.0)), CombatSystem.FACTION_MONSTER, dmg)
	if not hits.is_empty():
		FxHelper.spawn_hit_spark(char.get_tree(), (hits[0] as Node3D).global_position)
		Sfx.play_at(&"hit_impact", (hits[0] as Node3D).global_position, -4.0)
		# 砍中 BOSS 疊一层低沉重擊（boss_hit 檔一直閒置，這是它的場景）：
		# 小怪 hit_impact 太輕，BOSS 挨刀要有「砍在骨甲上」的分量
		# get("is_boss") 對沒有該欄位的節點回 null；bool(null) 在 4.8 會丟
		# 「Nonexistent 'bool' constructor」中斷 _sweep（2026-12-18 實機）。
		if (hits[0] as Node).get("is_boss") == true:
			Sfx.play_at(&"boss_hit", (hits[0] as Node3D).global_position, -6.0,
				randf_range(0.95, 1.05))


func exit() -> void:
	(char as PlayerController).pending_ability = null
