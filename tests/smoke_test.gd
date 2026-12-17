extends SceneTree
## 無頭 smoke test：跑 Main 場景 N 幀，檢查關鍵節點

var _frames := 0
var _main: Node = null
var _done := false


func _initialize() -> void:
	var ps: PackedScene = load("res://scenes/main/Main.tscn")
	if ps == null:
		print("SMOKE FAIL: cannot load Main.tscn")
		quit(1)
		return
	_main = ps.instantiate()
	root.add_child(_main)


func _process(_delta: float) -> bool:
	_frames += 1
	if _frames == 55 and not _done:
		_done = true
		var player := _main.get_node_or_null("Player")
		# iter-35：世界容器改由 WorldDirector 持有（RegionHost/World）。
		# 兼容直掛 World 的舊場景結構
		var world := _main.get_node_or_null("WorldDirector/RegionHost/World")
		if world == null:
			world = _main.get_node_or_null("World")
		var terrain := world.get_node_or_null("Terrain") if world else null
		var terrain_count := terrain.get_child_count() if terrain else 0
		var props := world.get_node_or_null("Props") if world else null
		var props_count := props.get_child_count() if props else 0
		var monsters := get_nodes_in_group("hostile_monster").size()
		var relics := 0
		for n in get_nodes_in_group("relic"):
			if is_instance_valid(n):
				relics += 1
		print("SMOKE player=", player != null,
			" terrain_tiles=", terrain_count,
			" props=", props_count,
			" monsters=", monsters,
			" relics=", relics)
		if player == null or terrain_count < 50 or props_count < 20 or monsters < 5 or relics < 3:
			print("SMOKE FAIL")
			quit(1)
		else:
			print("SMOKE PASS")
			# 讓 Main 自己收尾 BGM（stop＋擰 stream＋移除節點）。headless 無播放
			# 裝置，play() 過的 WAV 在退出時必報 ObjectDB／資源洩漏——Godot 4.8
			# 已知行為（最小重現：一個 play 過的 AudioStreamPlayer 怎麼清都洩漏），
			# 僅污染測試輸出，不影響真機。以 SMOKE PASS/FAIL 為準。
			if _main.has_method("_shutdown_bgm"):
				_main.call("_shutdown_bgm")
			await process_frame
			quit(0)
	return false
