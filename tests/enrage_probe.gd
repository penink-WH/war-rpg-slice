extends SceneTree
## enrage_probe.gd — enrage_test.gd 的 --script 啟動器：走正式 change_scene 進 Main，
## 再把測試節點掛進場景樹（同 roar_probe 範式：--script 模式 await 永不恢復）。


func _initialize() -> void:
	var ps: PackedScene = load("res://scenes/main/Main.tscn")
	if ps == null:
		print("ENRAGETEST FAIL: cannot load Main.tscn")
		quit(1)
		return
	change_scene_to_packed(ps)
	await process_frame
	await process_frame
	await process_frame
	var ts: Script = load("res://tests/enrage_test.gd")
	var probe := Node.new()
	probe.set_script(ts)
	probe.name = "EnrageProbe"
	get_root().add_child(probe)
