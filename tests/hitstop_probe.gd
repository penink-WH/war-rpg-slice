extends SceneTree
## hitstop_probe.gd — hitstop_test.gd 的 --script 啟動器（標準範式：
## --script 模式手動 add_child 的節點 _process 不驅動，測試邏輯必須
## 在正常場景處理鏈內跑）。載入 Main（自帶 /root/HitStop autoload）、
## 掛測試節點跑頓幀全路徑。


func _initialize() -> void:
	var ps: PackedScene = load("res://scenes/main/Main.tscn")
	if ps == null:
		print("HITSTOPTST FAIL: cannot load Main.tscn")
		quit(1)
		return
	change_scene_to_packed(ps)
	await process_frame
	await process_frame
	await process_frame
	var ts: Script = load("res://tests/hitstop_test.gd")
	var probe := Node.new()
	probe.set_script(ts)
	probe.name = "HitStopProbe"
	get_root().add_child(probe)
