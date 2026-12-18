extends State
## 主角移動狀態：Idle / Move / Run 由速度決定播放片段

var _was_moving := false

## 移動狀態的額外回魔＝基礎再生（Player.tres.mana_regen）的加成比例。
## 總回魔 = 基礎（PlayerController 每幀）+ 本加成（僅本狀態在場時），
## 站著/走路比挨打或揮刀時回得快——鼓勵「拉開距離回藍」的走位節奏。
## 數值平衡曲線由 tests/econ_probe 實測（iter-25 平衡巡視）
const REGEN_IDLE_BONUS_FRAC := 0.5
## 加減速（m/s²）：舊版直接把 velocity 設成目標值＝一幀由 0 跳 4、放鍵
## 一幀瞬停，走路像瞬移（2026-12-18 手感投訴）。0→4 約 0.12s、4→0 約 0.09s。
const ACCEL := 34.0
const DECEL := 46.0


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
		# iter-41：減速狀態（與怪物同規；目前玩家無減速來源，邏輯先備）
		var target := dir * speed * p.speed_scale()
		var hv := Vector3(p.velocity.x, 0.0, p.velocity.z)
		hv = hv.move_toward(Vector3(target.x, 0.0, target.z), ACCEL * delta)
		p.velocity.x = hv.x
		p.velocity.z = hv.z
		p.face_direction(dir, delta, 16.0)
		var moving_run := Input.is_key_pressed(KEY_SHIFT)
		if moving_run != _was_moving or _anim_state() != (&"Run" if moving_run else &"Move"):
			_was_moving = moving_run
			char.play_state(&"Run" if moving_run else &"Move", true)
	else:
		var hv2 := Vector3(p.velocity.x, 0.0, p.velocity.z)
		hv2 = hv2.move_toward(Vector3.ZERO, DECEL * delta)
		p.velocity.x = hv2.x
		p.velocity.z = hv2.z
		if hv2.length() > 0.35:
			# 放鍵後還有一小段緩衝：維持走路動畫，不要瞬切 Idle 滑步
			if _anim_state() != &"Move":
				char.play_state(&"Move", true)
		elif _anim_state() != &"Idle":
			char.play_state(&"Idle", true)
	p.regen_mana(
			p.stats.mana_regen * REGEN_IDLE_BONUS_FRAC if p.stats != null else 0.0,
			delta)


func _anim_state() -> StringName:
	var p := char as PlayerController
	if p.anim == null or p.anim.current_animation == &"":
		return &""
	return p.anim.current_animation


func _pick() -> void:
	char.play_state(&"Idle", true)
