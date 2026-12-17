class_name StateMachine
extends Node
## 通用狀態機：子節點必須是 State（含 enter/exit/update/handle_input）

signal state_changed(from_name: StringName, to_name: StringName)

@export var initial: StringName

var states := {}
var current: State = null
var owner_char: Node = null


func setup(owner_node: Node) -> void:
	owner_char = owner_node
	for c in get_children():
		if c is State:
			states[c.name] = c
			c.machine = self
			c.char = owner_node
	if initial != &"" and states.has(initial):
		_transition(initial)


func transition(to_name: StringName, event: Variant = null) -> void:
	if not states.has(to_name):
		push_warning("StateMachine: unknown state %s" % to_name)
		return
	_transition(to_name, event)


func _transition(to_name: StringName, event: Variant = null) -> void:
	var to_state: State = states[to_name]
	if to_state == current:
		return
	var from_name := &"" if current == null else current.name
	if current != null:
		current.exit()
	current = to_state
	# ★ 原實作慣例＝先 exit 再 enter：舊狀態 exit 會清共享資料（pending_ability），
	# 發生在新狀態 enter「之後」的場合讀得到；但為絕後患，狀態一律在 enter
	# 快照所需資料（見 PlayerCastState._ab），不依賴 transition 時序。
	current.enter(event)
	state_changed.emit(from_name, to_name)


func handle_input(event: InputEvent) -> void:
	if current != null:
		current.handle_input(event)


func update(delta: float) -> void:
	if current != null:
		current.update(delta)
