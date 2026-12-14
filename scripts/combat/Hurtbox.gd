class_name Hurtbox
extends Area3D
## 受擊判定盒：由 CombatSystem 統一收刀

signal damaged(amount: float, from_node: Node3D)

@export var owner_char: Node3D

var invincible := false


func take_hit(amount: float, from_node: Node3D) -> void:
	if invincible or not is_inside_tree():
		return
	damaged.emit(amount, from_node)


func set_invincible(v: bool) -> void:
	invincible = v
