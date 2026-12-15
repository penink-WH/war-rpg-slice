extends State
## 受擊硬直

var _timer := 0.0


func enter(_event: Variant = null) -> void:
	_timer = 0.0
	char.velocity.x = 0.0
	char.velocity.z = 0.0
	char.play_state(&"Hit")
	# 受擊音效：用 Hit 狀態當單一入口， melee sweep 與投射物共用一條路。
	# 3D 定位＋隨機 pitch（0.9-1.1）避免連續受擊聽起來像同一個樣本重複。
	# 音量 0dB：sword_hit 檔本身 RMS −23.8dBFS 是全庫最弱（混音巡視實測），
	# 再壓 dB 玩家受擊就聽不見了
	Sfx.play_at(&"sword_hit", char.global_position, 0.0,
			randf_range(0.9, 1.1))


func update(delta: float) -> void:
	_timer += delta
	if _timer >= 0.4:
		machine.transition(&"Move")
