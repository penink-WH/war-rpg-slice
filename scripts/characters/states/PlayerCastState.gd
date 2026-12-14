extends State
## 施法火球：動畫 hit_delay 時刻生成投射物

var _timer := 0.0
var _spawned := false
var _duration := 1.0


func enter(_event: Variant = null) -> void:
	_timer = 0.0
	_spawned = false
	var p := char as PlayerController
	var ab := p.pending_ability
	if ab != null and ab.anim_name != &"" and p.anim != null and p.anim.has_animation(ab.anim_name):
		p.anim.play(ab.anim_name, -0.1, Animation.LOOP_NONE)
		_duration = p.anim.get_animation(ab.anim_name).length
	else:
		char.play_state(&"Cast")
		_duration = 1.0


func update(delta: float) -> void:
	_timer += delta
	var p := char as PlayerController
	var ab: AbilityData = p.pending_ability
	if ab != null and not _spawned and _timer >= ab.hit_delay:
		_spawned = true
		_spawn(ab, p)
	if _timer >= _duration:
		machine.transition(&"Move")


func _spawn(ab: AbilityData, p: PlayerController) -> void:
	if ab.projectile_scene == null:
		return
	var proj := ab.projectile_scene.instantiate() as Projectile
	if proj == null:
		return
	var sc := char.get_tree().current_scene
	if sc != null:
		sc.add_child(proj)
	var muzzle := p.global_position + Vector3(0, 1.4, 0) - Vector3(p.global_transform.basis.z.x, 0, p.global_transform.basis.z.z) * 0.6
	proj.global_position = muzzle
	var dir := -Vector3(p.global_transform.basis.z.x, 0, p.global_transform.basis.z.z).normalized()
	proj.launch(dir, ab.damage, p, ab.hit_vfx)
	Sfx.play_at(&"fireball_cast", muzzle, -2.0, 1.1)
	# 施法風聲：延後到出手瞬間，與 cast 音疊層
	Sfx.play_at(&"spell_whoosh", muzzle, -6.0, 0.9, ab.hit_delay * 0.5)


func exit() -> void:
	(char as PlayerController).pending_ability = null
