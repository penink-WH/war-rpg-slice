extends SceneTree
## roar_probe.gd — roar_test.gd 的 --script 啟動器：走正式 change_scene 進 Main，
## 再把測試節點掛進場景樹（同 death_probe 範式：--script 模式 await 永不恢復）。


func _initialize() -> void:
	var ps: PackedScene = load("res://scenes/main/Main.tscn")
	if ps == null:
		print("ROARTEST FAIL: cannot load Main.tscn")
		quit(1)
		return
	change_scene_to_packed(ps)
	await process_frame
	await process_frame
	await process_frame
	var ts: Script = load("res://tests/roar_test.gd")
	var probe := Node.new()
	probe.set_script(ts)
	probe.name = "RoarProbe"
	get_root().add_child(probe)
