extends State
## 受擊硬直

var _timer := 0.0


func enter(_event: Variant = null) -> void:
	_timer = 0.0
	char.velocity.x = 0.0
	char.velocity.z = 0.0
	char.play_state(&"Hit")


func update(delta: float) -> void:
	_timer += delta
	if _timer >= 0.4:
		machine.transition(&"Move")
