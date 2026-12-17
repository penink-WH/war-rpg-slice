class_name TouchControls
extends CanvasLayer
## 行動平台觸控操作（iter-33，僅 Android/iOS 顯示，桌面完全透明零干擾）。
##
## 設計（對應第二階段需求 1「觸控要能玩」）：
## - 左下虛擬搖桿：拖曳 = 相機相對移動。注入方式 = 給四個 move_* action
##   各掛一個 InputEventJoypadMotion（axis 6/7 = Godot 官方 LSX/LSY 編號），
##   再用 Input.action_press 壓住。理由：PlayerController 讀
##   Input.get_axis("move_left","move_right")，Godot 對 action 的即時值
##   「事件壓住 → 軸值取挂在该 action 上的事件軸值」，所以不需要改
##   PlayerController 一行（不破壞既有鍵鼠/測試管线）。
## - 右側按鈕：斬擊/火球/翻滾/暫停 → 直接 Input.action_press/release
##   （attack 掛的是 MouseButtonDown，pressed 事件同样經 is_action_pressed）。
## - 螢幕空白區拖曳 = 轉向/俯仰：注入 InputEventMouseMotion.relative 給
##   玩家（PlayerController 只認 MOUSE_MODE_CAPTURED 下路徑，選單自動無效）。
##
## 平台閘：只掛在 Main.tscn（選單沒有玩家），且 is_touch_platform() 走
## OS.has_feature("mobile")。macOS 桌面／headless 測試（smoke/save 都直接
## change_scene 到 Main）→ 恆 false → visible=false
## 且完全不注入任何輸入，20 項測試管线零干擾。

var _joystick_base: ColorRect = null
var _joystick_knob: ColorRect = null
var _joy_touch_id := -1
var _joy_center := Vector2.ZERO
const JOY_RADIUS := 70.0
const JOY_DEAD := 0.16

var _look_touch_id := -1
var _look_prev := Vector2.ZERO
const LOOK_SENS := 1.0  # relative 原值直送，靈敏度由玩家 mouse_sensitivity 管

const _AXIS_X := 6  # Godot 標準 LSX
const _AXIS_Y := 7  # Godot 標準 LSY（下為正）

var _axis_events := {}  # action -> InputEventJoypadMotion（持有引用防 GC）
var _axis_held := {}    # action -> bool


## 平台來源（唯一事實來源）：OS 特徵。macOS/Windows/Linux 桌面恆 false →
## 完全不碰輸入；headless 測試管线零干擾。
static func is_touch_platform() -> bool:
	return OS.has_feature("mobile") or OS.has_feature("web_android") or OS.has_feature("web_ios")


func _ready() -> void:
	layer = 10
	process_mode = Node.PROCESS_MODE_ALWAYS
	if not is_touch_platform():
		# .tscn 已 visible=false（headless/桌面連 _ready 都不碰輸入）；
		# 這裡再擋一道：選單場景若誤掛也不會建 UI
		visible = false
		set_process_unhandled_input(false)
		return
	visible = true
	_make_axis_events()
	_build_ui()


func _make_axis_events() -> void:
	# 每個 move action 挂一個反向/正向的軸事件：
	# move_right: LSX +1 / move_left: LSX -1 / move_forward: LSY -1 / move_back: LSY +1
	_add_axis("move_right", _AXIS_X, 1.0)
	_add_axis("move_left", _AXIS_X, -1.0)
	_add_axis("move_forward", _AXIS_Y, -1.0)
	_add_axis("move_back", _AXIS_Y, 1.0)


func _add_axis(action: String, axis: int, sign_: float) -> void:
	var ev := InputEventJoypadMotion.new()
	ev.axis = axis
	ev.axis_value = sign_
	ev.device = 0
	_axis_events[action] = ev


## 摇桿向量 → 四 action 的軸值（0..1），死區內歸零。
func _apply_move_vec(v: Vector2) -> void:
	var mag := Vector2(v.x, v.y)
	if mag.length() < JOY_DEAD:
		mag = Vector2.ZERO
	elif mag.length() > 1.0:
		mag = mag.normalized()
	_set_axis("move_right", maxf(0.0, mag.x))
	_set_axis("move_left", maxf(0.0, -mag.x))
	_set_axis("move_forward", maxf(0.0, -mag.y))
	_set_axis("move_back", maxf(0.0, mag.y))


func _set_axis(action: String, value: float) -> void:
	var ev: InputEventJoypadMotion = _axis_events[action]
	var held: bool = value > 0.0
	# 持有引用時同步軸值：Godot 對「事件壓住」的 action 即時值取自挂載事件，
	# 半推摇桿要拿到半值而不是 1.0（get_axis 的模擬量感就靠這個）
	if held:
		ev.axis_value = value
	if held == _axis_held.get(action, false):
		return
	_axis_held[action] = held
	if held:
		Input.action_press(action, value)
	else:
		Input.action_release(action)


func _release_all() -> void:
	for action in _axis_held.keys():
		if _axis_held[action]:
			Input.action_release(action)
		_axis_held[action] = false


func _build_ui() -> void:
	var rect := get_viewport().get_visible_rect().size
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)

	_joystick_base = ColorRect.new()
	_joystick_base.color = Color(1, 1, 1, 0.10)
	_joystick_base.size = Vector2(JOY_RADIUS * 2.0, JOY_RADIUS * 2.0)
	_joystick_base.position = Vector2(60, rect.y - JOY_RADIUS * 2.0 - 60)
	_joystick_base.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_joystick_base)
	_joy_center = _joystick_base.position + _joystick_base.size / 2.0

	_joystick_knob = ColorRect.new()
	_joystick_knob.color = Color(1, 1, 1, 0.28)
	_joystick_knob.size = Vector2(52, 52)
	_joystick_knob.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_joystick_knob)
	_set_knob(Vector2.ZERO)

	_make_button("attack", "斬擊", Vector2(rect.x - 214, rect.y - 230), 96)
	_make_button("cast", "火球", Vector2(rect.x - 96, rect.y - 150), 84)
	_make_button("dodge", "翻滾", Vector2(rect.x - 332, rect.y - 130), 76)
	# 交談鍵（iter-36）：按 interact action → Main/InteractGate 開對話。
	# 對話面板的選項/繼續在觸控端走「對話」鍵（同 interact 語意）
	_make_button("interact", "交談", Vector2(rect.x - 214, rect.y - 340), 76)
	_make_button("pause", "II", Vector2(rect.x - 90, 24), 56)


func _make_button(action: String, label: String, pos: Vector2, side: float) -> void:
	var b := Button.new()
	b.text = label
	b.position = pos
	b.size = Vector2(side, side)
	b.focus_mode = Control.FOCUS_NONE
	b.add_theme_font_size_override("font_size", int(side * 0.28))
	b.mouse_filter = Control.MOUSE_FILTER_PASS
	b.button_down.connect(func(): Input.action_press(action))
	b.button_up.connect(func(): Input.action_release(action))
	add_child(b)


func _set_knob(offset: Vector2) -> void:
	if _joystick_knob != null:
		_joystick_knob.position = _joy_center - _joystick_knob.size / 2.0 + offset


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		if event.pressed:
			_on_touch_down(event.index, event.position)
		else:
			_on_touch_up(event.index)
	elif event is InputEventScreenDrag:
		_on_touch_drag(event.index, event.position)


func _on_touch_down(id: int, pos: Vector2) -> void:
	if pos.distance_to(_joy_center) <= JOY_RADIUS * 1.6 and _joy_touch_id < 0:
		_joy_touch_id = id
		return
	if _look_touch_id < 0:
		_look_touch_id = id
		_look_prev = pos


func _on_touch_up(id: int) -> void:
	if id == _joy_touch_id:
		_joy_touch_id = -1
		_apply_move_vec(Vector2.ZERO)
		_set_knob(Vector2.ZERO)
	elif id == _look_touch_id:
		_look_touch_id = -1


func _on_touch_drag(id: int, pos: Vector2) -> void:
	if id == _joy_touch_id:
		var off := pos - _joy_center
		if off.length() > JOY_RADIUS:
			off = off.normalized() * JOY_RADIUS
		_set_knob(off)
		_apply_move_vec(off / JOY_RADIUS)
	elif id == _look_touch_id:
		_inject_look(pos - _look_prev)
		_look_prev = pos


## 視角拖曳 → MouseMotion.relative 推給玩家（同鍵鼠管线）。
## 走 push_input 直送：Capture 判定在玩家端，選單/暫停（VISIBLE）自動無效。
func _inject_look(rel: Vector2) -> void:
	if rel == Vector2.ZERO:
		return
	var mm := InputEventMouseMotion.new()
	mm.relative = rel
	var player := get_tree().get_first_node_in_group("player")
	if player != null:
		player.push_input(mm, false)
