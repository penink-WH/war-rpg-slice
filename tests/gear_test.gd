extends SceneTree
## iter-39 装备系统验证（--script 模式，无窗口，checklist #9）。
##
## 验收面：
## 1. 资料层：resources/items/*.tres ≥15 件、3 部位齐、稀有度 ≥2 级、
##    每件有显示名＋至少一项战斗数值＋至少一种怪掉落率（禁零消费资料）
## 2. 掉落表：定种子 roll_drop 确定性；已持有不再进候选（不可重复取得）；
##    掉落率 0 的 kind 不掉
## 3. 装备→战斗数值闭环：给真玩家穿武器/护甲 →
##    stats.attack_damage_mult 上升、take_damage 实伤下降（防御减伤）；
##    卸下全部 → 回到基准（幂等覆写，非累加）
## 4. 金币：quest_completed 按 QuestDef.gold_reward 入账
## 5. 存档往返：snapshot → restore → 金币/持有/装备还原，
##    restore 未知 id 与「装备未持有」组合被清洗
##
## 跑法：godot --headless --path . --script tests/gear_test.gd
## ★ --script 模式雷区惯例（quest_test 同款）：autoload 经候选根取、
##   跨节点调用一律 .call()

var _frames := 0
var _phase := 0
var _fails: Array[String] = []
var _inv: Node = null
var _gm: Node = null
var _qs: Node = null
var _main: Node = null


func _check(ok: bool, msg: String) -> void:
	if not ok:
		_fails.append("FAIL: " + msg)


func _initialize() -> void:
	print("GEAR init")
	process_frame.connect(_first_frame, ConnectFlags.CONNECT_ONE_SHOT)


func _first_frame() -> void:
	for cand in [root, root.get_node_or_null("Root"),
			root.get_node_or_null("Root/Main")]:
		if cand == null:
			continue
		_gm = cand.get_node_or_null("GameManager")
		_qs = cand.get_node_or_null("QuestSystem")
		_inv = cand.get_node_or_null("InventorySystem")
		if _gm != null and _qs != null and _inv != null:
			break
	_check(_inv != null, "InventorySystem autoload 未就绪")
	if _inv == null:
		_finish()
		return
	# ★ 测试开局先删存档：InventorySystem._ready 现在会从磁碟回填
	# （iter-39 读档修复），前置测试段与玩家闭环都要「从零」的背包，
	# 任何残留 save1.json（其他测试写的）都会污染基准守门。
	var du := DirAccess.open("user://")
	if du != null and du.file_exists("save1.json"):
		du.remove("save1.json")
	_test_defs()
	_test_drop_table()
	_test_save_roundtrip_logic()
	_test_save_autoload_restore()
	# ★ 玩家数值闭环要「从零」的背包状态：上面三段把 owned/gold 弄髒了，
	#   而 _enter_hook 的基准守门读 equipment_hook_count()==0——髒背包若
	#   已有玩家挂着装备线，基准就记不下（踩坑：base_atk 量到 1.08）。
	#   重置成开局态再进链。
	_inv.set("owned", {})
	_inv.set("gold", 0)
	_inv.call("unequip", &"weapon")
	_inv.call("unequip", &"armor")
	_inv.call("unequip", &"trinket")
	# 玩家 _enter_hook 的基准守门读 equipment_hook_count()==0；上一局
	# （若有）玩家 free 时连线自动移除，此处必为 0，不为 0 就是状态泄漏
	# ── 玩家数值闭环（推到下一帧）──
	_phase = 1


func _physics_process(_dt: float) -> bool:
	_frames += 1
	if _phase == 1 and _frames > 2:
		_phase = 2
		_start_player_chain.call_deferred()
	if _phase == 3 and _frames % 20 == 0:
		_phase = 4
		_player_chain.call_deferred()
	return false


func _start_player_chain() -> void:
	var ps: PackedScene = load("res://scenes/main/Main.tscn")
	if ps == null:
		_check(false, "Main.tscn 载入失败")
		_finish()
		return
	_main = ps.instantiate()
	root.add_child(_main)
	# Main._ready 有 await process_frame（save_test 同款时序教訓）：
	# 轮询等 Player 节点出现，出现即进链（不在 _physics_process 里 await）
	_phase = 3


func _player_chain() -> void:
	if _main == null:
		return
	var pl := _main.find_child("Player", true, false) as Node
	var _guard := 0
	while pl == null and _guard < 240:
		await process_frame
		_guard += 1
		pl = _main.find_child("Player", true, false) as Node
	if pl == null:
		_check(false, "Main 未生成 Player")
		_finish()
		return
	# 再等兩幀讓 Main._ready 的 await 鏈跑完（玩家 stats/abilities 就緒）
	await process_frame
	await process_frame
	# ── 装备→战斗数值闭环 ──
	var stats: Resource = pl.get("stats")
	_check(stats != null, "玩家 stats 缺失")
	if stats == null:
		_finish()
		return
	# ★ 等「本局玩家已接上背包裝備線」再測（_enter_hook 尾端才接線，
	#   比 Player 節點出現晚；未接線時 equip 寫了背包但没人套到 stats——
	#   實測踩坑：早一幀量到 base+0.47、卸裝後殘留 1.47）
	var inv_node := root.get_node_or_null("InventorySystem") \
		if root.get_node_or_null("InventorySystem") != null \
		else root.get_node_or_null("Root/InventorySystem")
	var hooked := false
	var _guard2 := 0
	while not hooked and _guard2 < 120:
		await process_frame
		_guard2 += 1
		hooked = inv_node != null \
			and int(inv_node.call("equipment_hook_count")) > 0
	if not hooked:
		_check(false, "玩家未接上装备线（_enter_hook 未完成）")
		_finish()
		return
	# 基準＝接線完成時讀 stats 現值：_enter_hook 保证此时未套过装
	var base_atk: float = stats.get("attack_damage_mult")
	var base_mana: float = pl.get("max_mana")
	# 注入三件（各部位一件，数值已知：+0.35 atk / +0.20 def / +1.2 mregen）
	for id in ["blade_warlord", "plate_crypt", "sigil_warlord"]:
		_inv.call("add_item", id)
	_check(bool(_inv.call("equip", "blade_warlord")), "装备巨刃失败")
	_check(bool(_inv.call("equip", "plate_crypt")), "装备板甲失败")
	_check(bool(_inv.call("equip", "sigil_warlord")), "装备兵符失败")
	_check(is_equal_approx(
		float(stats.get("attack_damage_mult")), base_atk + 0.35 + 0.12),
		"武器+饰品攻击加值未生效 %s" % str(stats.get("attack_damage_mult")))
	# 防御减伤：defense=0.20+0.06=0.26 → 100 伤应只扣 74
	pl.set("hp", 500.0)
	pl.call("take_damage", 100.0, null)
	var lost: float = 500.0 - float(pl.get("hp"))
	_check(lost > 60.0 and lost < 88.0,
		"防御减伤未生效（实扣 %.1f，期望 ~74）" % lost)
	# 卸下全部 → 幂等回基准
	_inv.call("unequip", &"weapon")
	_inv.call("unequip", &"armor")
	_inv.call("unequip", &"trinket")
	_check(is_equal_approx(float(stats.get("attack_damage_mult")), base_atk),
		"卸下后攻击未回基准")
	_check(is_equal_approx(float(pl.get("defense")), 0.0), "卸下后防御未归零")
	_check(is_equal_approx(float(pl.get("max_mana")), base_mana),
		"卸下后蓝上限未回基准")
	# ── 金币：quest_completed → gold_reward 入账 ──
	var before: int = _inv.call("gold_amount")
	# Q1 gold_reward=10（.tres 实值）；直接发正式信号走真接线
	_gm.emit_signal("quest_completed", &"guard_watch")
	_check(int(_inv.call("gold_amount")) == before + 10,
		"任务金币入账错误 %d → %d" % [before, _inv.call("gold_amount")])
	_finish()


## 1. 资料层契约
func _test_defs() -> void:
	var items: Dictionary = _inv.get("items")
	_check(items.size() >= 15, "装备件数 %d < 15" % items.size())
	var slots := {}
	var rarities := {}
	for id in items:
		var it: Resource = items[id]
		var slot := String(it.get("slot"))
		slots[slot] = true
		rarities[int(it.get("rarity"))] = true
		_check(String(it.get("display_name")) != "", "%s 无显示名" % id)
		_check(String(it.get("description")) != "", "%s 无描述" % id)
		var has_stat: bool = float(it.get("attack_mult_add")) > 0.0 \
			or float(it.get("defense_add")) > 0.0 \
			or float(it.get("max_hp_add")) > 0.0 \
			or float(it.get("max_mana_add")) > 0.0 \
			or float(it.get("mana_regen_add")) > 0.0
		_check(has_stat, "%s 零战斗数值（零消费资料）" % id)
		_check(not (it.get("drop_chances") as Dictionary).is_empty(),
			"%s 无掉落来源" % id)
	for s in [&"weapon", &"armor", &"trinket"]:
		_check(slots.has(String(s)), "部位 %s 无装备" % s)
	_check(rarities.size() >= 2, "稀有度只有 %d 级" % rarities.size())


## 2. 掉落表：确定性＋不可重复＋kind 过滤
func _test_drop_table() -> void:
	_inv.set("drop_seed", 7)
	var a: Resource = _inv.call("roll_drop", "boss")
	_inv.set("drop_seed", 7)
	var b: Resource = _inv.call("roll_drop", "boss")
	_check(a == b, "同种子 roll_drop 不确定")
	# boss 掉落池非空（.tres 实值：巨刃/板甲/兵符 100%）
	_check(a != null, "seed=7 boss 无掉落（期望有）")
	if a != null:
		var aid := String(a.get("id"))
		# 持有后同种子必须换件或 null（不可重复取得）
		_inv.call("add_item", aid)
		_inv.set("drop_seed", 7)
		var c: Resource = _inv.call("roll_drop", "boss")
		_check(c == null or String(c.get("id")) != aid,
			"已持有的 %s 重复掉落" % aid)
	# 全 pool 持有后不掉：warrior 池全数注入
	var items: Dictionary = _inv.get("items")
	for id in items:
		var it: Resource = items[id]
		if float((it.get("drop_chances") as Dictionary).get("warrior", 0.0)) > 0.0:
			_inv.call("add_item", id)
	_inv.set("drop_seed", 3)
	_check(_inv.call("roll_drop", "warrior") == null,
		"warrior 池抽空后仍掉宝")
	_inv.set("drop_seed", null)


## 5. snapshot/restore 逻辑（存档清洗）
func _test_save_roundtrip_logic() -> void:
	_inv.call("add_gold", 42)
	_inv.call("add_item", "sword_knight")
	_inv.call("equip", "sword_knight")
	var snap: Dictionary = _inv.call("snapshot")
	# 清场后从快照还原
	_inv.set("gold", 0)
	_inv.set("owned", {})
	_inv.call("unequip", &"weapon")
	_inv.call("restore", snap)
	_check(int(_inv.call("gold_amount")) == 42, "restore 金币错误")
	_check(bool(_inv.call("is_owned", "sword_knight")), "restore 持有错误")
	_check(String(_inv.call("equipped_id_in", &"weapon")) == "sword_knight",
		"restore 装备错误")
	# 脏数据清洗：装备引用未持有的 id → 该部位清空；未知 id 丢弃
	_inv.call("restore", {
		"gold": 5,
		"owned": ["sword_bronze", "not_an_item"],
		"equipment": {"weapon": "plate_crypt", "armor": "sword_bronze"},
	})
	_check(String(_inv.call("equipped_id_in", &"weapon")) == "",
		"装备未持有 id 未被清洗")
	_check(not bool(_inv.call("is_owned", "not_an_item")), "未知 id 未被丢弃")
	_check(String(_inv.call("equipped_id_in", &"armor")) == "sword_bronze",
		"合法装备被误清洗")


## 5b. 读档回填端到端（iter-39 修复回归）：InventorySystem._ready 必须
## 在 autoload 阶段就把磁碟存档的金币/持有/装备回填——否则玩家 _enter_hook
## 接線時背包是空的，存檔裝備永遠不上身（實測：atk 1.0 應 1.35）。
## 做法：寫帶裝備的存檔 → 手動重跑 _ready（模拟引擎重启 autoload）→ 查账本。
func _test_save_autoload_restore() -> void:
	var js := JSON.new()
	var data := {
		"version": 1,
		"relics_collected": 0, "monsters_total": 20, "monsters_killed": 3,
		"player_hp": 120.0, "player_mana": 80.0,
		"quests": {}, "npcs_unlocked": [], "region": "arena",
		"inventory": {
			"gold": 33,
			"owned": ["blade_warlord", "plate_crypt"],
			"equipment": {"weapon": "blade_warlord",
				"armor": "plate_crypt", "trinket": ""},
		},
	}
	var f := FileAccess.open("user://save1.json", FileAccess.WRITE)
	f.store_string(js.stringify(data))
	f.close()
	_inv.call("_ready")  # 模拟 autoload 重启：从磁碟回填
	_check(int(_inv.call("gold_amount")) == 33,
		"autoload 回填金币错误 %d" % _inv.call("gold_amount"))
	_check(String(_inv.call("equipped_id_in", &"weapon")) == "blade_warlord",
		"autoload 回填装备错误")
	_check(bool(_inv.call("is_owned", "plate_crypt")), "autoload 回填持有错误")
	# 清理：删檔＋重置回空背包（后续段落要从零态）
	var du := DirAccess.open("user://")
	if du != null and du.file_exists("save1.json"):
		du.remove("save1.json")
	_inv.set("gold", 0)
	_inv.set("owned", {})
	_inv.call("unequip", &"weapon")
	_inv.call("unequip", &"armor")
	_inv.call("unequip", &"trinket")


func _finish() -> void:
	if not _fails.is_empty():
		for f in _fails:
			print(f)
		print("GEARTEST FAIL (%d)" % _fails.size())
	else:
		print("GEARTEST PASS")
	quit(0 if _fails.is_empty() else 1)
