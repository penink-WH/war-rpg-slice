extends SceneTree
## death_probe.gd — death_test.gd 的 --script 啟動器：
## 載入 Main、把測試節點掛進去（process_mode=ALWAYS 在結算暫停中存活），
## 測試節點自己跑完整死亡路徑並 quit()。
## 為什麼要這樣拆：Godot 4.8 實測 --script 模式下 `await physics_frame`
## 永不恢復，測試邏輯必須在正常場景處理鏈內執行。


func _initialize() -> void:
	var ps: PackedScene = load("res://scenes/main/Main.tscn")
	if ps == null:
		print("DEATHTEST FAIL: cannot load Main.tscn")
		quit(1)
		return
	# 走正式換場路徑：current_scene 由 change_scene 維護（測試 phase 3
	# 靠 current_scene 的場景檔路徑判定「已自動回主選單」）
	change_scene_to_packed(ps)
	# 等場景真的進樹（change_scene 是 deferred）再掛 probe
	await process_frame
	await process_frame
	await process_frame
	var ts: Script = load("res://tests/death_test.gd")
	var probe := Node.new()
	probe.set_script(ts)
	probe.name = "DeathProbe"
	get_root().add_child(probe)
