extends State
## 魔物死亡：通知 GameManager、播死亡動畫、延遲移除

var _timer := 0.0
var _notified := false


func enter(_event: Variant = null) -> void:
	_timer = 0.0
	char.velocity = Vector3.ZERO
	char.play_state(&"Die")
	char.collision_layer = 1
	char.collision_mask = 1
	if char.hurtbox != null:
		char.hurtbox.set_invincible(true)
		char.hurtbox.monitoring = false
	if not _notified:
		_notified = true
		char.died.emit()
		GameManager.on_monster_died(char)
		if char.is_boss:
			# BOSS：怒吼取代一般死亡音效、播更久（體積大）＋聲波環＋鏡頭震動
			Sfx.play_at(&"boss_roar", char.global_position, 0.0)
			var ring := get_node_or_null("/root/RingFx")
			if ring != null:
				ring.call("spawn_roar_ring", char.global_position, 0.0)
				ring.call("spawn_roar_ring", char.global_position, 0.35)
			CameraShake.add_shake(0.35, 0.4)
		else:
			Sfx.play_at(&"monster_die", char.global_position, -3.0)


func update(delta: float) -> void:
	_timer += delta
	char.velocity.x = 0.0
	char.velocity.z = 0.0
	if _timer >= 2.0:
		char.queue_free()
