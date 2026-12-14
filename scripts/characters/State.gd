class_name State
extends Node
## 狀態基類，子類覆寫四個鉤子

var machine: StateMachine = null
var char: Node = null


func enter(_event: Variant = null) -> void:
	pass


func exit() -> void:
	pass


func update(_delta: float) -> void:
	pass


func handle_input(_event: InputEvent) -> void:
	pass


func on_anim_finished() -> void:
	pass

