extends Node3D
## 一次性特效：進樹即發射，粒子播完自動移除（兜底計時器防洩漏）


func _ready() -> void:
	for c in get_children():
		if c is GPUParticles3D:
			c.emitting = true
			c.finished.connect(queue_free, CONNECT_ONE_SHOT)
	get_tree().create_timer(2.0).timeout.connect(queue_free)
