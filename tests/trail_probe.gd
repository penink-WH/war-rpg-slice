extends SceneTree
## iter-23 驗收（headless --script 模式，與 whoosh_test 同慣例：
## 用自備 _process 幀計數驅動相位，不 await 訊號——await 在此模式永不恢復）。

var _frames := 0
var _phase := 0
var _ok := true
var _max_shells := 0
var _t: Node = null
var _main: Node = null


func _initialize() -> void:
	var ps: PackedScene = load("res://scenes/main/Main.tscn")
	if ps == null:
		print("TRAILTEST FAIL: cannot load Main.tscn")
		quit(1)
		return
	_main = ps.instantiate()
	root.add_child(_main)
	_t = root.get_node_or_null("AfterImageTrails")
	if _t == null:
		print("TRAILTEST FAIL: autoload missing")
		quit(1)


func _process(_delta: float) -> bool:
	_frames += 1
	match _phase:
		0:
			if _frames == 90:
				_phase = 1
				if _t.get("_player") == null or _t.get("_model_root") == null:
					_fail("trails did not attach player/ModelRoot")
		1:
			if _frames == 95:
				_phase = 2
				_dodge()
		2:
			var shells: Array = _t.get("_shells") as Array
			if shells != null and shells.size() > _max_shells:
				_max_shells = shells.size()
			if _frames == 135:
				_phase = 3
				_check_shells()
		3:
			if _frames == 180:
				_phase = 4
				if bool(_t.get("_enabled")):
					_fail("trails still enabled after dodge exit")
		4:
			if _frames == 200:
				_finish()
	return false


func _dodge() -> void:
	var pl := _main.get_node_or_null("Player")
	if pl == null:
		_fail("no player")
		return
	pl.mana = 10000.0
	pl.cooldowns.clear()
	var dodge_ab: Variant = null
	for ab in pl.abilities:
		if ab.attack_type == &"dodge":
			dodge_ab = ab
	if dodge_ab == null:
		_fail("dodge ability not wired")
		return
	if not pl.try_cast(dodge_ab):
		_fail("try_cast(dodge) false")
		return
	var cur: StringName = pl.machine.current.name if pl.machine.current != null else &""
	if cur != &"Dodge":
		_fail("state after dodge = %s" % String(cur))
	if not bool(_t.get("_enabled")):
		_fail("trails not enabled on dodge enter")


func _check_shells() -> void:
	if _max_shells < 2:
		_fail("shells never spawned (max=%d)" % _max_shells)
		return
	for rec in (_t.get("_shells") as Array):
		var node := rec.get("node") as Node
		if node == null or not node.is_inside_tree():
			_fail("shell not in scene tree")
			return


func _finish() -> void:
	_t.call("clear")
	var left: Array = _t.get("_shells") as Array
	if left.size() != 0:
		_fail("clear() left %d shells" % left.size())
	print("TRAILTEST ", "PASS" if _ok else "FAIL", " max_shells=", _max_shells)
	if is_instance_valid(_main) and _main.has_method("_shutdown_bgm"):
		_main.call("_shutdown_bgm")
	quit(0 if _ok else 1)


func _fail(msg: String) -> void:
	if _ok:
		_ok = false
	print("TRAILTEST FAIL: ", msg)
