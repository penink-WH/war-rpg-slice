class_name PlayerController
extends CharacterBase
## 第三人稱主角：WASD 相對相機移動、滑鼠轉向相機、三招式（斬擊/火球/閃避）

signal camera_yaw_changed(yaw: float)

@export var abilities: Array[AbilityData] = []

var input_dir := Vector3.ZERO
var cam_pivot: Node3D = null
var cam_pitch := 0.35
var mouse_sensitivity := Constants.MOUSE_SENSITIVITY_DEFAULT
var cooldowns := {}
var pending_ability: AbilityData = null
var move_speed_scale := 1.0

## 魔力再生改讀資料驅動 resources/characters/Player.tres（iter-25 平衡巡視：
## 原 @onready 硬編 4.0 散落代碼，resources 是數值唯一來源）
var mana_regen: float = 0.0


func _enter_hook() -> void:
	# faction 必須在進樹前（.tscn）就設為 player，這裡不再改（Godot 4.8 的
	# 群組/屬性互動 bug：運行動詞改 @export StringName 會扭曲群組歸屬）。
	# 只加不減：從怪物場景實例化出來的殘留 "monster" 標記在此忽略，
	# 所有判定一律用 friendly_player / hostile_monster 群組。
	add_to_group("player")
	add_to_group("friendly_player")
	mouse_sensitivity = float(ConfigStore.get_value(
		"mouse_sensitivity", Constants.MOUSE_SENSITIVITY_DEFAULT))
	for ab in abilities:
		cooldowns[ab.id] = 0.0
	mana_regen = stats.mana_regen if stats != null else 0.0
	GameManager.player_hp_changed.emit(hp, _max_hp())
	GameManager.player_mana_changed.emit(mana, _max_mana())
	hp_changed.connect(func(h, m): GameManager.player_hp_changed.emit(h, m))
	mana_changed.connect(func(v, m): GameManager.player_mana_changed.emit(v, m))
	died.connect(func(): GameManager.on_player_died())


func _unhandled_input(event: InputEvent) -> void:
	if GameManager.state != GameManager.AppState.PLAYING:
		return
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		if cam_pivot != null:
			cam_pivot.rotation.y -= event.relative.x * mouse_sensitivity
			rotation.y = cam_pivot.rotation.y
			camera_yaw_changed.emit(cam_pivot.rotation.y)
			cam_pivot.rotation.x = clampf(
				cam_pivot.rotation.x + event.relative.y * mouse_sensitivity,
				Constants.CAMERA_PITCH_MIN, Constants.CAMERA_PITCH_MAX)
		return
	if machine == null or machine.current == null:
		return
	var st: StringName = machine.current.name
	if st == &"Die" or st == &"Hit":
		return
	if event.is_action_pressed("attack"):
		try_cast(abilities[0])
	elif event.is_action_pressed("cast"):
		if abilities.size() > 1:
			try_cast(abilities[1])
	elif event.is_action_pressed("dodge"):
		# 走統一入口：有冷卻/魔力檢查（Dodge.tres 資料驅動），冷卻中不放無敵滾
		if abilities.size() > 2:
			try_cast(abilities[2])
		else:
			machine.transition(&"Dodge")


func _physics_process(delta: float) -> void:
	# 收集輸入方向（相機相對）
	input_dir = Vector3.ZERO
	input_dir.x = Input.get_axis("move_left", "move_right")
	input_dir.z = Input.get_axis("move_back", "move_forward")
	if input_dir.length_squared() > 1.0:
		input_dir = input_dir.normalized()
	if cam_pivot != null:
		input_dir = input_dir.rotated(Vector3.UP, cam_pivot.rotation.y)
	for k in cooldowns.keys():
		cooldowns[k] = maxf(0.0, cooldowns[k] - delta)
	# 全局回魔唯一入口＝本行（數值讀 Player.tres.mana_regen）。
	# PlayerMoveState 另有「站著回得快」的加成（該狀態在場時疊加），
	# 其他狀態（Attack/Cast/Hit/Die/Dodge）不再各自回魔——
	# iter-25 平衡巡視收斂：回魔散落多處會把總回魔藏進狀態疊加裡
	regen_mana(mana_regen, delta)
	super(delta)


func can_use(ab: AbilityData) -> bool:
	return cooldowns.get(ab.id, 0.0) <= 0.0 and mana >= ab.mana_cost


func try_cast(ab: AbilityData) -> bool:
	if not can_use(ab):
		return false
	if ab.attack_type == &"dodge":
		# 閃避不進攻擊/施法狀態：扣藍進冷卻後直接走狀態機 Dodge
		if not spend_mana(ab.mana_cost):
			return false
		cooldowns[ab.id] = ab.cooldown
		machine.transition(&"Dodge")
		return true
	if not spend_mana(ab.mana_cost):
		return false
	cooldowns[ab.id] = ab.cooldown
	pending_ability = ab
	machine.transition(&"Cast" if ab.attack_type == &"projectile" else &"Attack")
	return true
