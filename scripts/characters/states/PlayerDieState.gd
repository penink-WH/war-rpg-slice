extends State
## 死亡：播放死亡動畫，通知 GameManager

var _timer := 0.0
var _notified := false


func enter(_event: Variant = null) -> void:
	_timer = 0.0
	_notified = false
	char.velocity = Vector3.ZERO
	char.play_state(&"Die")
	if not _notified:
		_notified = true
		char.died.emit()


func update(delta: float) -> void:
	_timer += delta
	char.velocity.x = 0.0
	char.velocity.z = 0.0
	if _timer > Constants.RESPAWN_DELAY and GameManager.state == GameManager.AppState.PLAYING:
		# 重生由 SpawnSystem/GameManager 處理，這裡只待機
		pass
