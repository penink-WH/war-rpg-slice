extends Node
## 主場景編排：開局生成世界內容、綁定勝負結算

@onready var spawn_system: Node = $SpawnSystem
@onready var player: Node3D = $Player


func _ready() -> void:
	GameManager.start_game()
	# 等兩幀：第一幀讓 World._ready 完成拼場與出生點，第二幀讓 ModelHost 掛好模型
	await get_tree().process_frame
	await get_tree().process_frame
	spawn_system.spawn_all()
	GameManager.game_won.connect(_on_won)
	GameManager.game_lost.connect(_on_lost)
	# 掉出世界外視為死亡（例如地圖破洞）
	get_tree().create_timer(0.5).timeout.connect(_check_fall)
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _check_fall() -> void:
	if GameManager.state != GameManager.AppState.PLAYING:
		return
	if is_instance_valid(player) and player.global_position.y < -25.0:
		player.take_damage(9999.0, null)
		player.global_position = Vector3(0, 0.1, -6)


func _on_won() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func _on_lost() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("pause"):
		if GameManager.state == GameManager.AppState.PLAYING:
			GameManager.set_paused(true)
		elif GameManager.state == GameManager.AppState.PAUSED:
			GameManager.set_paused(false)
	elif event is InputEventKey and event.pressed and event.physical_keycode == KEY_R:
		if GameManager.state == GameManager.AppState.WON or GameManager.state == GameManager.AppState.LOST:
			get_tree().paused = false
			get_tree().reload_current_scene()
