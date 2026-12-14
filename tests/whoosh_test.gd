extends SceneTree
## whoosh 接入驗證（headless）：
## 1) Sfx.play_at 延後播放路徑（delay_sec>0 → player.play(delay)）不崩潰、
##    AudioStreamPlayer3D 進樹且有正確位置。
## 2) 玩家 try_cast(slash/fireball) 後狀態機進 Attack/Cast（即 _sweep/_spawn
##    會執行到 Sfx.play_at(whoosh) 那行——若 play_at 簽名錯誤會直接報錯）。

var _frames := 0
var _main: Node = null
var _phase := 0
var _ok := true


func _initialize() -> void:
	var ps: PackedScene = load("res://scenes/main/Main.tscn")
	if ps == null:
		print("WHOOSHTEST FAIL: cannot load Main.tscn")
		quit(1)
		return
	_main = ps.instantiate()
	root.add_child(_main)


func _process(_delta: float) -> bool:
	_frames += 1
	match _phase:
		0:
			if _frames == 55:
				_phase = 1
				_test_delayed_play()
		1:
			if _frames == 70:
				_phase = 2
				_cast(&"slash", &"Attack")
		2:
			if _frames == 110:
				_phase = 3
				_cast(&"fireball", &"Cast")
		3:
			if _frames == 150:
				_phase = 4
				_finish()
	return false


func _test_delayed_play() -> void:
	# 直接呼叫帶 delay 的新簽名；缺檔靜默略過也算路徑過
	Sfx.play_at(&"sword_whoosh", Vector3(1.0, 0.0, 1.0), -8.0, 0.75, 0.2)
	Sfx.play_at(&"spell_whoosh", Vector3(-1.0, 0.0, -1.0), -6.0, 0.9, 0.15)
	await process_frame
	await process_frame
	var found := 0
	for c in root.get_children():
		if c is AudioStreamPlayer3D and (c.is_playing() or c.get_playback_position() > 0.0):
			found += 1
	if found < 2:
		# play(delay) 之後 is_playing()==true；若被 queue_free 表示路徑斷
		_fail("delayed 3D players not alive: %d" % found)


func _cast(ability_id: StringName, expect_state: StringName) -> void:
	var player := _main.get_node_or_null("Player")
	if player == null:
		_fail("no player")
		return
	var target: Variant = null
	for ab in player.abilities:
		if ab.id == ability_id:
			target = ab
	if target == null:
		_fail("ability %s missing" % String(ability_id))
		return
	# 冷卻可能未就绪：直接清冷卻並補魔
	player.cooldowns[ability_id] = 0.0
	player.mana = 999.0
	if not player.try_cast(target):
		_fail("try_cast(%s) false" % String(ability_id))
		return
	var cur := &""
	if player.machine != null and player.machine.current != null:
		cur = player.machine.current.name
	if cur != expect_state:
		_fail("state after %s = %s expect %s"
			% [String(ability_id), String(cur), String(expect_state)])


func _finish() -> void:
	print("WHOOSHTEST ", "PASS" if _ok else "FAIL")
	if is_instance_valid(_main) and _main.has_method("_shutdown_bgm"):
		_main.call("_shutdown_bgm")
	await process_frame
	quit(0 if _ok else 1)


func _fail(msg: String) -> void:
	_ok = false
	print("WHOOSHTEST FAIL: ", msg)
