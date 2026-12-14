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
	# Die 之後（含結算暫停期）解除受擊判定：結算面板出現後的在途投射物與
	# 遺留 melee_sweep 不應再對屍體扣血（實測會重複觸發受擊路徑）。
	# 每幀重設：結算 pause 時 Hurtbox 仍處理（Area3D 預設 ALWAYS），
	# 任何後來的 set_invincible(false) 都會在下一幀被蓋回。
	if char.hurtbox != null:
		char.hurtbox.set_invincible(true)
	if _timer > Constants.RESPAWN_DELAY and GameManager.state == GameManager.AppState.PLAYING:
		# 結算與回主選單由 GameManager 的遊戲層計時器處理（本狀態在場景
		# 暫停後不再更新，倒數不能掛在這裡）
		pass
