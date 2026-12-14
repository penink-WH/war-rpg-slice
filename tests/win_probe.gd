extends SceneTree
## win_probe.gd — win_test.gd 的 --script 啟動器（架構同 death_probe）：
## 走 change_scene 正式路徑進 Main，測試節點掛 root 用 _process 相位機跑。


func _initialize() -> void:
	var ps: PackedScene = load("res://scenes/main/Main.tscn")
	if ps == null:
		print("WINTEST FAIL: cannot load Main.tscn")
		quit(1)
		return
	change_scene_to_packed(ps)
	await process_frame
	await process_frame
	await process_frame
	var ts: Script = load("res://tests/win_test.gd")
	var probe := Node.new()
	probe.set_script(ts)
	probe.name = "WinProbe"
	get_root().add_child(probe)
