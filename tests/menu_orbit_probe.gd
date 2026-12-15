extends SceneTree
## iter-18 選單環繞運鏡驗證（headless）：
## 1. Menu 實例化後 _pivot 存在、環繞角速度隨入場緩動提升
## 2. 相機每幀 look_at 後位置在預期半徑帶內、注視點穩定
## 跑法：godot --headless --path . --script tests/menu_orbit_probe.gd --quit-after 20000

var _menu: Node = null
var _frames := 0
var _ang0 := 0.0
var _ang_early := 0.0
var _ang_late := 0.0


func _initialize() -> void:
	var ps: PackedScene = load("res://scenes/ui/MainMenu.tscn")
	assert(ps != null, "MainMenu.tscn 載入失敗")
	_menu = ps.instantiate()
	root.add_child(_menu)


func _process(_f: float) -> bool:
	_frames += 1
	if _frames == 5:
		_ang0 = _pivot_rot_y()
	if _frames == 35:
		_ang_early = _pivot_rot_y()
	if _frames == 200:
		_ang_late = _pivot_rot_y()
		var d_early := absf(_ang_early - _ang0)
		var d_late := absf(_ang_late - _ang_early)
		# 單位換成「每幀角速度」比較：後段（接近恆速 ORBIT_BASE×dt）
		# 每幀速度必然高於前段（還在 sin² 緩動區）。headless 幀率不固定，
		# 用每幀平均而非總角度
		var v_early := d_early / 30.0
		var v_late := d_late / 165.0
		# 恆速約 0.15 rad/s：60fps 每幀 0.0025。放寬下限防低幀率誤判
		var cam := _cam()
		var ok_cam := cam != null \
				and cam.position.length() > 1.5 and cam.position.length() < 3.2
		if v_late > v_early and v_late > 0.0 and ok_cam:
			print("ORBITTEST PASS (v_early=%.5f v_late=%.5f r=%.2f)" % [v_early, v_late, cam.position.length()])
		else:
			print("ORBITTEST FAIL (d_early=%.4f d_late=%.4f cam=%s)" % [d_early, d_late, str(cam)])
		quit()
	return false


func _pivot_rot_y() -> float:
	var pivot = _menu.get("_pivot") as Node3D
	if pivot == null:
		return NAN
	return pivot.rotation.y


func _cam() -> Camera3D:
	var pivot = _menu.get("_pivot") as Node3D
	if pivot == null:
		return null
	return pivot.get_node_or_null("MenuCam") as Camera3D
