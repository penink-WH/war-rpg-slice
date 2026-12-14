extends Node
## 測試輔助：--shots-dir <dir> 啟動時，先截主選單，再進遊戲從多角度截圖後離開。
## 直接控制相機（不經 CameraRig），保證每張都是「俯視角色＋場景」的遊戲感畫面。
## 只在帶有自訂指令參數時啟用，正式版不受影響。
## 注意：截圖需要真實渲染，必須用「非 headless」模式跑（配合 macOS 虛擬顯示或離屏）。

var _dir := ""
var _frames := 0
var _shots := 0
var _in_game := false
var _menu_done := false
const MAX_SHOTS := 3
const ANGLES := [0.0, PI * 0.66, PI * 1.33]


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	for i in args.size():
		if args[i] == "--shots-dir" and i + 1 < args.size():
			_dir = args[i + 1]
			break
	if _dir == "":
		set_process(false)
		return
	# 強制從主選單開始（正式入口 Main.tscn 不受影響）。
	# 注意：不能用 node_added＋change_scene 在 Main._ready 執行中途切走——
	# 那會讓 Main 的協程在已移出樹的節點上繼續跑（HUD/相機漏進選單畫面）。
	# 改成等首幀（Main 完整就緒）後再切。
	get_tree().node_added.connect(_on_root_ready, CONNECT_ONE_SHOT)


func _on_root_ready(_n: Node) -> void:
	# 等 Main 完整跑完 _ready（含 await 幀）再切，避免它的協程在移出樹後
	# 繼續執行（設 MOUSE_MODE_CAPTURED、綁相機等，會污染選單畫面）
	for i in 15:
		await get_tree().process_frame
	get_tree().change_scene_to_file("res://scenes/ui/MainMenu.tscn")


func _go_menu() -> void:
	get_tree().change_scene_to_file("res://scenes/ui/MainMenu.tscn")


func _process(_delta: float) -> void:
	_frames += 1
	if _frames == 90 and not _menu_done:
		_menu_done = true
		_snap("menu.png")
		return
	# 選單截圖後等 2 秒（約 120 幀）讓選單世界建好，再進遊戲
	if _menu_done and not _in_game and _frames == 450:
		_in_game = true
		get_tree().change_scene_to_file("res://scenes/main/Main.tscn")
		return
	if _in_game and _shots < MAX_SHOTS and _frames % 70 == 50 and _frames > 500:
		var scene := get_tree().current_scene
		if scene == null or scene.name != &"Main":
			return
		var player := scene.get_node_or_null("Player") as Node3D
		var cam := get_viewport().get_camera_3d()
		if player == null or cam == null:
			return
		# 把相機直接擺到玩家的斜後上方（繞圈）
		var ang: float = ANGLES[_shots]
		var offset := Vector3(sin(ang) * 3.2, 1.9, cos(ang) * 3.2)
		cam.global_position = player.global_position + offset
		cam.look_at(player.global_position + Vector3(0, 0.8, 0), Vector3.UP)
		_shots += 1
		await get_tree().process_frame
		await get_tree().process_frame
		var img := get_viewport().get_texture().get_image()
		img.save_png(_dir.path_join("shot_%d.png" % _shots))
		if _shots >= MAX_SHOTS:
			get_tree().quit()


func _snap(name_s: String) -> void:
	await get_tree().process_frame
	var img := get_viewport().get_texture().get_image()
	img.save_png(_dir.path_join(name_s))
