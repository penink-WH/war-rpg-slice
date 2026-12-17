extends CanvasLayer
## 暫停選單：Esc 開關。繼續／存檔並返回主選單。
## process_mode=WHEN_PAUSED：暫停時本選單仍收輸入。

@onready var panel: Panel = %PausePanel
@onready var save_hint: Label = %SaveHint


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_WHEN_PAUSED
	panel.visible = false
	var btns := $Root/PausePanel/Buttons
	btns.get_node("ResumeBtn").pressed.connect(_on_resume)
	btns.get_node("SettingsBtn").pressed.connect(_on_settings)
	btns.get_node("SaveQuitBtn").pressed.connect(_on_save_and_quit)
	var fonts: Font = load("res://assets/fonts/NotoSansTC.ttf")
	if fonts != null:
		for b in btns.get_children():
			if b is Button:
				(b as Button).add_theme_font_override("font", fonts)
		var t := $Root/PausePanel.get_node("Title") as Label
		if t != null:
			t.add_theme_font_override("font", fonts)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("pause"):
		if GameManager.state == GameManager.AppState.PLAYING:
			_open()
		elif GameManager.state == GameManager.AppState.PAUSED:
			_close()
		get_viewport().set_input_as_handled()


func _open() -> void:
	GameManager.set_paused(true)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	save_hint.text = ""
	panel.visible = true


func _close() -> void:
	panel.visible = false
	GameManager.set_paused(false)
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _on_settings() -> void:
	var ps: PackedScene = load("res://scenes/ui/SettingsMenu.tscn")
	if ps != null:
		add_child(ps.instantiate())


func _on_resume() -> void:
	_close()


func _on_save_and_quit() -> void:
	var player := get_tree().get_first_node_in_group("player")
	# iter-35：記錄目前區域（讀檔回到該區入口）。靜態函式內用絕對路徑取
	# autoload 之外的場景節點；換場中的競態用 get_node_or_null 兜底
	var region := ""
	var dir := get_tree().current_scene.get_node_or_null("WorldDirector") if get_tree().current_scene != null else null
	if dir != null:
		region = String(dir.get("current_id"))
	if SaveSystem.save_game(player, GameManager, region):
		save_hint.text = "已存檔"
	else:
		save_hint.text = "存檔失敗"
	GameManager.set_paused(false)
	GameManager.state = GameManager.AppState.MENU
	get_tree().paused = false
	# 換場前釋放玩家（同 HUD 結算按鈕）：迴避 4.8 remove_from_group 群組
	# 改名 bug 讓玩家節點跨場景殘留進主選單背景戰役
	if player != null and is_instance_valid(player):
		player.free()
	get_tree().change_scene_to_file("res://scenes/ui/MainMenu.tscn")
