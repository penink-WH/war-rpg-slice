class_name Hurtbox
extends Area3D
## 受擊判定盒：由 CombatSystem 統一收刀

signal damaged(amount: float, from_node: Node3D)
## iter-41 狀態效果鉤子：nova 命中減速等。owner 角色自接（MonsterAI）
signal status_applied(kind: StringName, value: float, duration: float, source: Node)

@export var owner_char: Node3D

var invincible := false


func take_hit(amount: float, from_node: Node3D) -> void:
	if invincible or not is_inside_tree():
		return
	damaged.emit(amount, from_node)


## iter-41：對本盒的主人施加狀態效果（目前唯一用者＝冰霜新星減速）。
func apply_status(kind: StringName, value: float, duration: float, source: Node) -> void:
	if invincible or not is_inside_tree():
		return
	status_applied.emit(kind, value, duration, source)


func set_invincible(v: bool) -> void:
	invincible = v
