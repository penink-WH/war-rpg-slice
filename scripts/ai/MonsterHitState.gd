extends State
## 魔物受擊

var _timer := 0.0


func enter(_event: Variant = null) -> void:
	_timer = 0.0
	char.velocity.x = 0.0
	char.velocity.z = 0.0
	char.play_state(&"Hit")


func update(delta: float) -> void:
	_timer += delta
	if _timer >= 0.35:
		machine.transition(&"Main")
