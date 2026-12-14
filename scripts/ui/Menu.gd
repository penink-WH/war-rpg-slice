extends Control
## 主選單：開始新遊戲／繼續遊戲（有存檔才亮）／離開。
## 背景為真實場景鏡頭（World + Knight 模型），非純色幾何。

@onready var continue_btn: Button = %ContinueBtn

signal backdrop_ready

var _world_ready := false


func _ready() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	GameManager.state = GameManager.AppState.MENU
	AudioBuses.ensure_buses()
	ConfigStore.apply_audio()
	var fonts: Font = load("res://assets/fonts/NotoSansTC.ttf")
	if fonts != null:
		for n in find_children("*", "Label", true, false):
			(n as Label).add_theme_font_override("font", fonts)
		for n in find_children("*", "Button", true, false):
			(n as Button).add_theme_font_override("font", fonts)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	GameManager.state = GameManager.AppState.MENU
	# 只有明確要求載入（選單「繼續遊戲」）才消費旗標，否則清除殘留
	var load_pending := false
	if GameManager.has_meta("load_pending"):
		load_pending = bool(GameManager.get_meta("load_pending"))
		GameManager.remove_meta("load_pending")
	continue_btn.disabled = not (load_pending and SaveSystem.has_save())
	$Panel/Buttons/NewGameBtn.pressed.connect(_on_new_game)
	continue_btn.pressed.connect(_on_continue)
	$Panel/Buttons/SettingsBtn.pressed.connect(_on_settings)
	$Panel/Buttons/QuitBtn.pressed.connect(func(): get_tree().quit())
	_build_backdrop()


func _on_settings() -> void:
	var ps: PackedScene = load("res://scenes/ui/SettingsMenu.tscn")
	if ps != null:
		add_child(ps.instantiate())


## 背景：真實世界場景＋騎士模型，相機環繞，渲染進 SubViewport。
func _build_backdrop() -> void:
	var ws := get_node_or_null("ViewportContainer/Viewport/WorldSpawn") as Node3D
	if ws == null:
		return
	var world_ps: PackedScene = load("res://scenes/world/World.tscn")
	if world_ps == null:
		return
	var w := world_ps.instantiate()
	ws.add_child(w)
	# World.tscn 內已自帶 Sun＋WorldEnvironment，不需補燈。
	# 但它的 WorldEnvironment 只對 main viewport 生效；選單背景在 SubViewport，
	# 要有自己的環境（天空背景），否則背景是黑色且透明時露出遊戲 HUD。
	var sub_env := WorldEnvironment.new()
	var sub_e := Environment.new()
	sub_e.background_mode = Environment.BG_SKY
	var sky := Sky.new()
	sky.sky_material = ProceduralSkyMaterial.new()
	sub_e.sky = sky
	# 地平線黑帶修法（SubViewport 版）：調亮 ProceduralSkyMaterial 的 ground 色
	# 貼近霧色＋加大 sky_curvature，讓地平線附近被天空/霧撐亮。
	# 注意：ground_* 與 sky_curvature 在 ProceduralSkyMaterial 上，不在 Environment。
	# （實測反例：Environment.sky_max_luminance 會把整片天空壓成均勻灰、
	# 遮死漸層；volumetric fog 是 Forward+ 限定，Mobile 渲染器直接忽略）
	var psm := sky.sky_material as ProceduralSkyMaterial
	if psm != null:
		psm.ground_bottom_color = Color(0.45, 0.38, 0.32)
		psm.ground_horizon_color = Color(0.76, 0.64, 0.5)
		psm.sky_horizon_color = Color(0.78, 0.66, 0.52)
		psm.sky_energy_multiplier = 1.25
	sub_e.fog_enabled = true
	sub_e.fog_light_color = Color(0.78, 0.66, 0.52)
	sub_e.fog_density = 0.02
	sub_e.fog_sky_affect = 0.55
	sub_e.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	sub_e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	sub_e.ambient_light_color = Color(0.75, 0.78, 0.85)
	sub_e.ambient_light_energy = 0.7
	sub_env.environment = sub_e
	ws.add_child(sub_env)
	var player_ps: PackedScene = load("res://scenes/characters/Player.tscn")
	if player_ps != null:
		var p := player_ps.instantiate()
		p.position = Vector3(0, 0.1, 0)
		ws.add_child(p)
	_pivot = Node3D.new()
	ws.add_child(_pivot)
	var cam := Camera3D.new()
	# 低角度近拍主角：拉近並稍向下看，讓畫面以角色＋周圍地磚為主，
	# 避開遠景地磚縫隙露出的黑色地平線
	cam.position = Vector3(0, 1.3, 2.2)
	cam.fov = 50.0
	_pivot.add_child(cam)
	cam.look_at(Vector3(0, 1.1, 0), Vector3.UP)
	# 相機的 viewport 就是所在 SubViewport，自動成為該視窗的 current
	cam.current = true
	_world_ready = true
	# 注意：不能在这里 emit——_ready 呼叫鏈中監聽者若同步 change_scene，
	# 本節點會「正在進入樹時被釋放」直接崩潰。延後一幀再發。
	call_deferred("emit_signal", "backdrop_ready")


var _pivot: Node3D = null


func _process(delta: float) -> void:
	if _world_ready and _pivot != null:
		_pivot.rotate_y(delta * 0.15)


func _on_new_game() -> void:
	if GameManager.has_meta("load_pending"):
		GameManager.remove_meta("load_pending")
	GameManager.state = GameManager.AppState.BOOT
	get_tree().paused = false
	get_tree().change_scene_to_file("res://scenes/main/Main.tscn")


func _on_continue() -> void:
	GameManager.state = GameManager.AppState.BOOT
	get_tree().paused = false
	# Main 場景的 Main.gd 偵測 load_pending 旗標執行讀檔
	GameManager.set_meta("load_pending", true)
	get_tree().change_scene_to_file("res://scenes/main/Main.tscn")
