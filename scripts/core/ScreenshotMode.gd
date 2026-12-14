extends Node
## 測試輔助：--shots-dir <dir> 啟動時，從多個角度截圖後離開。
## 直接控制相機（不經 CameraRig），保證每張都是「俯視角色＋場景」的遊戲感畫面。
## 只在帶有自訂指令參數時啟用，正式版不受影響。

var _dir := ""
var _frames := 0
var _shots := 0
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


func _process(_delta: float) -> void:
	_frames += 1
	if _frames % 70 == 10 and _shots < MAX_SHOTS:
		var scene := get_tree().current_scene
		if scene == null:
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
