extends State
## 閃避翻滚：向輸入方向位移，期間無敵

const AbilityFx := preload("res://scripts/fx/AbilityFx.gd")

var _timer := 0.0
var _duration := 0.6
var _impulse := Vector3.ZERO
const DIST := 3.2


func enter(event: Variant = null) -> void:
	_timer = 0.0
	var p := char as PlayerController
	var dir := p.input_dir
	if dir.length_squared() < 0.01:
		var fwd := Vector3(p.global_transform.basis.z)
		dir = Vector3(fwd.x, 0, fwd.z)
	dir = Vector3(dir.x, 0, dir.z)
	if dir.length_squared() < 0.001:
		dir = Vector3(0, 0, 1)
	dir = dir.normalized()
	_impulse = dir * (DIST / _duration)
	p.face_direction(dir, 0.1, 30.0)
	if p.hurtbox != null:
		p.hurtbox.set_invincible(true)
	char.play_state(&"Dodge")
	Sfx.play(&"dodge", -6.0)
	AbilityFx.dust(char.get_tree(), p.global_position)
	AbilityFx.flash(char.get_tree(), p.global_position + Vector3(0, 0.9, 0),
		Color(1.0, 0.85, 0.5), 0.4, 3.0)
	# 金色殘影拖尾：翻滚期間逐幀留殼（autoload，見 AfterImageTrails）
	var trails := char.get_node_or_null("/root/AfterImageTrails")
	if trails != null:
		trails.start()


func update(delta: float) -> void:
	_timer += delta
	var p := char as PlayerController
	p.velocity.x = _impulse.x
	p.velocity.z = _impulse.z
	if _timer >= _duration:
		machine.transition(&"Move")


func exit() -> void:
	var p := char as PlayerController
	if p.hurtbox != null:
		p.hurtbox.set_invincible(false)
	var trails := char.get_node_or_null("/root/AfterImageTrails")
	if trails != null:
		trails.stop()
