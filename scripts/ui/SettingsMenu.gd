extends CanvasLayer
## 設定選單：音量（主/SFX/BGM）與滑鼠靈敏度滑條，獨立 Modal CanvasLayer。
## 由主選單或暫停選單開啟；變動立即持久化（ConfigStore）並套用到音訊 bus。
## 掛在開啟者之下：暫停時開啟可隨 WHEN_PAUSED 收輸入，主選單（未暫停）也可用。

signal closed

const SENS_MIN := 0.0008
const SENS_MAX := 0.006

var _sliders := {}


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	$Root/Dim.gui_input.connect(_on_dim_input)
	var fonts: Font = load("res://assets/fonts/NotoSansTC.ttf")
	if fonts != null:
		for n in find_children("*", "Label", true, false):
			(n as Label).add_theme_font_override("font", fonts)
		for n in find_children("*", "Button", true, false):
			(n as Button).add_theme_font_override("font", fonts)
	_sliders = {
		"master_volume": %MasterSlider,
		"sfx_volume": %SfxSlider,
		"bgm_volume": %BgmSlider,
	}
	for key in _sliders:
		var s: HSlider = _sliders[key]
		s.value = float(ConfigStore.get_value(key, 1.0))
		s.value_changed.connect(_on_volume_changed.bind(key))
	var sens: HSlider = %SensSlider
	sens.min_value = SENS_MIN
	sens.max_value = SENS_MAX
	sens.step = 0.0001
	sens.value = float(ConfigStore.get_value(
		"mouse_sensitivity", Constants.MOUSE_SENSITIVITY_DEFAULT))
	sens.value_changed.connect(_on_sens_changed)
	$Root/Panel/Buttons/CloseBtn.pressed.connect(_close)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		_close()
		get_viewport().set_input_as_handled()


func _on_dim_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed:
		_close()


func _close() -> void:
	closed.emit()
	queue_free()


func _on_volume_changed(value: float, key: String) -> void:
	ConfigStore.set_value(key, value)
	ConfigStore.apply_volume_now(key)


func _on_sens_changed(value: float) -> void:
	ConfigStore.set_value("mouse_sensitivity", value)
	# 場內即時生效（暫停選單拖完繼續即生效；主選單無玩家則略過）
	var player := get_tree().get_first_node_in_group("player")
	if player != null and "mouse_sensitivity" in player:
		player.mouse_sensitivity = value
