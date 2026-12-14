extends SceneTree
## 召喚落地特效專項驗證（headless）：
## 1. _release_summons 除生成怪物外，還在場景掛上 SummonBurst 特效節點
## 2. 特效一次性（one_shot）、有貼花（Rune MeshInstance3D）與塵爆（GPUParticles3D）
## 3. 特效有兜底計時器會清掉（不洩漏）。注意 headless 無渲染，particle
##    finished 訊號不觸發、create_timer 幀率不穩定——清理只能在真機驗證，
##    本測只驗生成數量與結構（30 幀內計時器多半未到期，不檢查殘留）。

var _frames := 0
var _main: Node = null
var _phase := 0
var _ok := true
var _fx_after := 0
var _expected := 2


func _initialize() -> void:
	var ps: PackedScene = load("res://scenes/main/Main.tscn")
	if ps == null:
		print("SUMMONFX FAIL: cannot load Main.tscn")
		quit(1)
		return
	_main = ps.instantiate()
	root.add_child(_main)


## 特效掛在 BOSS 的父節點（Main 場景根）。headless --script 模式不做全域
## class_name 型別轉換（雷），一律 duck-typing 走 get_children。
## 計數要掃整棵樹並用 get_name()：同幀第二個實例被 Godot 改名
## "@Node3D@xxx"（unique_name_in_owner 的 "SummonBurst" 只有一份），
## 只數 "SummonBurst" 前綴會少算一個（實測 1<2 的根因）。
func _fx_count() -> int:
	var n := 0
	var stack: Array = [_main]
	while not stack.is_empty():
		var nd: Node = stack.pop_back()
		for c in nd.get_children():
			if c.get_script() != null \
					and String(c.get_script().resource_path).ends_with("OneShotFx.gd"):
				n += 1
			stack.append(c)
	return n


func _process(_delta: float) -> bool:
	_frames += 1
	if _phase == 0 and _frames == 60:
		var bs: Node = null
		for m in get_nodes_in_group("boss_warlord"):
			bs = m
			break
		if bs == null:
			print("SUMMONFX FAIL: no boss")
			_finish(false)
			return true
		var st: Node = bs.get_node_or_null("StateMachine/Main")
		var ws := load("res://scenes/characters/monsters/SkeletonWarrior.tscn")
		if st == null or ws == null:
			print("SUMMONFX FAIL: state or warrior scene missing")
			_finish(false)
			return true
		st.set("summon_scene", ws)
		# 注意：SceneTree._process 回傳 true 會直接結束主迴圈（等同退出），
		# 階段處理裡絕對不能 await——改同步執行，計數在下一幀的 phase 1 讀。
		var queued: int = st.call("_summon", bs)
		_expected = queued if queued > 0 else 2
		_phase = 1
		_frames = 0
	if _phase == 1 and _frames == 2:
		_fx_after = _fx_count()
		# 內容檢查：取第一個特效看結構（同樣不靠節点名，認腳本）
		var seen := false
		var stack: Array = [_main]
		while not stack.is_empty() and not seen:
			var nd: Node = stack.pop_back()
			for c in nd.get_children():
				if c.get_script() != null \
						and String(c.get_script().resource_path).ends_with("OneShotFx.gd"):
					if c.get_node_or_null("Rune") == null:
						print("SUMMONFX FAIL: burst has no Rune decal")
						_ok = false
					if c.get_node_or_null("Dust") == null:
						print("SUMMONFX FAIL: burst has no Dust particles")
						_ok = false
					seen = true
					break
				stack.append(c)
		_phase = 2
		_frames = 0
	if _phase == 2 and _frames == 30:
		if _fx_after < _expected:
			print("SUMMONFX FAIL: bursts=", _fx_after, " expect ", _expected)
			_ok = false
		var left := _fx_count()
		print("SUMMONFX ", "PASS" if _ok else "FAIL",
			" (bursts=", _fx_after, ", left_30f=", left, ")")
		_finish(_ok)
	return false


func _finish(ok: bool) -> void:
	if is_instance_valid(_main) and _main.has_method("_shutdown_bgm"):
		_main.call("_shutdown_bgm")
	_clear_all_streams(root)
	await process_frame
	quit(0 if ok else 1)


func _clear_all_streams(n: Node) -> void:
	if n is AudioStreamPlayer or n is AudioStreamPlayer3D:
		n.stream = null
	for c in n.get_children():
		_clear_all_streams(c)
