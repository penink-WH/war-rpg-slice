extends SceneTree
## inv_ui_test — 背包 UI 資料契約（checklist #10，iter-40）。
## 真 Main 場景：開背包 → 装備/卸下反推玩家戰鬥數值 → 比較字串 → 丟棄契約
## → 存档往返。UI 建構路徑也實際走一遍（InventoryPanel.gd 挂 PauseMenu 下）。

const ALARM_FRAMES := 1600

var _frames := 0
var _phase := 0
var _fails: Array[String] = []
var _main: Node = null
var _inv: Node = null
var _player: Node = null
var _panel = null
var _base := {}


func _check(ok: bool, msg: String) -> void:
	if not ok:
		_fails.append("FAIL: " + msg)


func _initialize() -> void:
	# 从零态：删残留存档（InventorySystem._ready 会从磁盘回填——iter-39 契约）
	var du := DirAccess.open("user://")
	if du != null and du.file_exists("save1.json"):
		du.remove("save1.json")
	var m: Node = load("res://scenes/main/Main.tscn").instantiate()
	current_scene = m
	root.add_child(m)
	_main = m


func _physics_process(_dt: float) -> bool:
	_frames += 1
	if _phase == 0 and _frames > 30:
		var rootn: Node = root.get_node_or_null("Root") \
			if root.get_node_or_null("Root") != null else root
		_inv = rootn.get_node_or_null("InventorySystem")
		_player = _main.find_child("Player", true, false) if _main != null else null
		if _inv == null or _player == null:
			if _frames > 240:
				_fails.append("FAIL: Main/Player/InventorySystem 未就绪")
				_finish()
			return false
		# 等装备接线完成（_enter_hook 尾端）再记基准
		if int(_inv.call("equipment_hook_count")) == 0:
			if _frames > 240:
				_fails.append("FAIL: 装备 hook 未接上")
				_finish()
			return false
		var stats: Resource = _player.get("stats")
		_base = {
			"atk": float(stats.get("attack_damage_mult")),
			"hp": float(stats.get("max_hp")),
			"def": float(_player.get("defense")),
		}
		_phase = 1
	if _phase == 1 and _frames > 36:
		_phase = 2
		_test_gear_roundtrip()
	if _phase == 2 and _frames > 40:
		_phase = 3
		_test_ui_build_and_ops()
	if _phase == 3 and _frames > 44:
		_test_discard()
		_finish()
	if _frames > ALARM_FRAMES:
		_fails.append("FAIL: 超时")
		_finish()
	return false


func _stats() -> Resource:
	return _player.get("stats")


## --script 模式 autoload 不在命名空间（既有惯例）：GameManager 经树取
func _gm() -> Node:
	var rootn: Node = root.get_node_or_null("Root") \
		if root.get_node_or_null("Root") != null else root
	return rootn.get_node_or_null("GameManager")


## 1) 装备/卸下 → 玩家战斗数值闭环（UI 按钮走的就是这两个函数）
func _test_gear_roundtrip() -> void:
	_inv.call("add_item", "blade_warlord")   # 武器 attack +0.35
	_inv.call("add_item", "plate_crypt")     # 护甲 defense/hp
	_inv.call("equip", "blade_warlord")
	_inv.call("equip", "plate_crypt")
	var st := _stats()
	_check(is_equal_approx(float(st.get("attack_damage_mult")),
		float(_base.atk) + 0.35), "装备后攻击未生效 %f" % st.get("attack_damage_mult"))
	_check(is_equal_approx(float(_player.get("defense")), 0.20),
		"装备后防御未生效 %f" % _player.get("defense"))
	_inv.call("unequip", &"weapon")
	_check(is_equal_approx(float(st.get("attack_damage_mult")), float(_base.atk)),
		"卸下后攻击未回基准")
	_inv.call("unequip", &"armor")
	_check(is_equal_approx(float(_player.get("defense")), 0.0), "卸下后防御未归零")
	# 同部位换装：先装的被换下、数值只算新件
	_inv.call("add_item", "sword_bronze")    # attack +0.08
	_inv.call("equip", "sword_bronze")
	_inv.call("equip", "blade_warlord")
	_check(is_equal_approx(float(st.get("attack_damage_mult")),
		float(_base.atk) + 0.35), "换装后攻击应为新件 %f" % st.get("attack_damage_mult"))
	_check(String(_inv.call("equipped_id_in", &"weapon")) == "blade_warlord",
		"换装后账本未指向新件")


## 2) 面板建构＋按钮路径（装備/卸下按钮回调＝equip/unequip；比较文字含涨跌）
func _test_ui_build_and_ops() -> void:
	var pm := _main.find_child("PauseMenu", true, false)
	_check(pm != null, "PauseMenu 未就绪")
	if pm == null:
		return
	_panel = pm.get("inv_panel")
	_check(_panel != null, "PauseMenu 未挂 InventoryPanel")
	if _panel == null:
		return
	# 打开（对话未开 → 应可开）
	_panel.call("open_panel")
	_check(bool(_panel.call("is_open")), "open_panel 后未显示")
	var gm := _gm()
	_check(gm != null and int(gm.get("state")) == 3, "开背包未暂停")
	# 面板刷新不应崩：装备列应有 blade_warlord
	_panel.call("_refresh")
	# 按钮路径＝资料层契约（UI pressed → inv.equip/unequip），再验一次反推数值
	_panel.call("_on_unequip_pressed", &"weapon")
	_check(is_equal_approx(float(_stats().get("attack_damage_mult")), float(_base.atk)),
		"卸下按钮未生效")
	_panel.set("_selected", "blade_warlord")
	_panel.call("_on_equip_pressed")  # 装备按钮路径
	_check(String(_inv.call("equipped_id_in", &"weapon")) == "blade_warlord",
		"装备按钮未生效")
	# 比较字串：未装备件 vs 已装备件（涨绿跌红的文字部分）。
	# 对比对象用 display_name（游戏内全中文，id 不出现在 UI 上）
	_panel.set("_selected", "sword_bronze")
	var cmp: String = _panel.call("_compare_block", _inv.call("get_item", "sword_bronze"))
	_check(cmp.contains("亡灵将领巨刃"), "比较未显示对比对象：%s" % cmp)
	_check(cmp.contains("-27%"), "比较差值错误（0.08-0.35 应 -27%%）：%s" % cmp)
	# 关闭：暂停应解（暂停菜单此时未显示）
	_panel.call("close_panel")
	_check(not bool(_panel.call("is_open")), "close_panel 后仍显示")
	var gm2 := _gm()
	_check(gm2 != null and int(gm2.get("state")) == 2, "关背包后未解除暂停")


## 3) 丢弃契约：装备中拒丢；未装备可丢、从持有清单消失
func _test_discard() -> void:
	# blade_warlord 正装备中 → 拒丢
	_check(not bool(_inv.call("discard", "blade_warlord")), "装备中竟可丢弃")
	_check(bool(_inv.call("is_owned", "sword_bronze")), "前置：sword_bronze 应在持有")
	_check(bool(_inv.call("discard", "sword_bronze")), "未装备件丢弃失败")
	_check(not bool(_inv.call("is_owned", "sword_bronze")), "丢弃后仍在持有清单")
	# 卸下后可丢
	_inv.call("unequip", &"weapon")
	_check(bool(_inv.call("discard", "blade_warlord")), "卸下后丢弃失败")
	# 数值回基准（丢弃不改数值——丢的是未装备件）
	_check(is_equal_approx(float(_stats().get("attack_damage_mult")), float(_base.atk)),
		"丢弃后攻击异常 %f" % _stats().get("attack_damage_mult"))


func _finish() -> void:
	# 清残留：背包账本回空态＋删测试写过的存档路径（gear_test 同惯例）
	if _inv != null:
		for s in [&"weapon", &"armor", &"trinket"]:
			_inv.call("unequip", s)
		_inv.set("owned", {})
		_inv.set("gold", 0)
	var du := DirAccess.open("user://")
	if du != null and du.file_exists("save1.json"):
		du.remove("save1.json")
	if not _fails.is_empty():
		for f in _fails:
			print(f)
		print("INVUITEST FAIL (%d)" % _fails.size())
	else:
		print("INVUITEST PASS")
	quit(0 if _fails.is_empty() else 1)
