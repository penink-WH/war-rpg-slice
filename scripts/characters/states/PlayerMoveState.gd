extends State
## 主角移動狀態：Idle / Move / Run 由速度決定播放片段

var _was_moving := false


func enter(_event: Variant = null) -> void:
	_was_moving = false
	_pick()


func update(delta: float) -> void:
	var p := char as PlayerController
	var dir := p.input_dir
	if dir.length_squared() > 0.01:
		var speed := p.stats.move_speed
		if Input.is_key_pressed(KEY_SHIFT):
			speed = p.stats.run_speed
		p.velocity.x = dir.x * speed
		p.velocity.z = dir.z * speed
		p.face_direction(dir, delta, 14.0)
		var moving_run := Input.is_key_pressed(KEY_SHIFT)
		if moving_run != _was_moving or _anim_state() != (&"Run" if moving_run else &"Move"):
			_was_moving = moving_run
			char.play_state(&"Run" if moving_run else &"Move", true)
	else:
		p.velocity.x = 0.0
		p.velocity.z = 0.0
		if _anim_state() != &"Idle":
			char.play_state(&"Idle", true)
	p.regen_mana(2.0, delta)


func _anim_state() -> StringName:
	var p := char as PlayerController
	if p.anim == null or p.anim.current_animation == &"":
		return &""
	return p.anim.current_animation


func _pick() -> void:
	char.play_state(&"Idle", true)
