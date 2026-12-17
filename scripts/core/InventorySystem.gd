extends Node
## InventorySystem — 背包／装备／金币 autoload（iter-39，checklist #9）。
##
## 职责边界（强度只在这一处进战斗数值）：
##  · 掉落：听 GameManager.monster_died(m, kind) → roll_drop(kind)，
##    物品进背包并飘字（不直接改任何战斗数值）。
##  · 装备：equip(id) 写 equipment[slot] → emit equipment_changed →
##    玩家自行把加成套到 stats（attack_damage_mult）、mana_regen、
##    max_mana、defense（CharacterBase.take_damage 单点减伤）。
##  · 金币：quest_completed 发放 gold_reward（#13 的钱包落地）。
##  · 存档：snapshot()/restore()，SaveSystem 经树取用（QuestSystem 惯例）。
##
## 数值来源：全部 resources/items/*.tres（ItemDef），代码零魔法数字。

signal inventory_changed
signal equipment_changed(slot: StringName, item: Resource)
signal gold_changed(gold: int)

## 3 个装备部位（#9 契约）
const SLOTS: Array[StringName] = [&"weapon", &"armor", &"trinket"]

const ITEMS_DIR := "res://resources/items"

## 掉落伪随机种子（测试可 set 后重跑；null＝每局真随机）
var drop_seed: Variant = null
var _rng := RandomNumberGenerator.new()

## 资料层：id -> ItemDef（开机扫 ITEMS_DIR，.tres 是唯一来源）
var items := {}
## 持有（不可重复取得契约：每件只能持有一份）
var owned := {}
## 已装备：slot -> item id（"" = 该部位空）
var equipment := {}
var gold := 0


func _ready() -> void:
	_rng.randomize()
	_scan_items()
	for s in SLOTS:
		equipment[s] = ""
	# ★ 启动即回填存档装备（金币/持有）：autoload 顺序 InventorySystem
	# 在 GameManager 之後，而任何 Main 玩家 _enter_hook 都晚於全部 autoload
	# _ready——玩家接線時背包必已是存檔態，不需要讀檔路径再回填一次。
	# 舊檔缺 inventory 欄＝維持開局態（空背包）。
	var data: Variant = SaveSystem.load_game()
	if data != null:
		var iv: Variant = data.get("inventory", {})
		if iv is Dictionary and not (iv as Dictionary).is_empty():
			restore(iv)
	var gm := get_node_or_null("/root/GameManager")
	if gm != null:
		if gm.has_signal("monster_died"):
			gm.connect("monster_died", Callable(self, "_on_monster_died"))
		if gm.has_signal("quest_completed"):
			gm.connect("quest_completed", Callable(self, "_on_quest_completed"))


## 开机扫描 items 目录（不硬列清单：新增 .tres 自动生效）
func _scan_items() -> void:
	items.clear()
	var dir := DirAccess.open(ITEMS_DIR)
	if dir == null:
		push_warning("InventorySystem: 找不到 %s" % ITEMS_DIR)
		return
	for f in dir.get_files():
		# 編輯期檔名 sword_bronze.tres、匯出後 sword_bronze.tres.remap
		# （實測：去掉整個副檔名會連 .tres 一起去掉 → Resource not found）
		var base := f.trim_suffix(".remap")
		if not base.ends_with(".tres"):
			continue
		var path := ITEMS_DIR + "/" + base
		var res := load(path)
		if res != null and res.get("id") != null \
				and String(res.get("id")) != "":
			items[String(res.get("id"))] = res


# ── 查询 ──────────────────────────────────────────────────────────────

func get_item(id: String) -> Resource:
	return items.get(id, null)


func is_owned(id: String) -> bool:
	return owned.has(id)


func equipped_in(slot: StringName) -> Resource:
	var id := String(equipment.get(slot, ""))
	return get_item(id) if id != "" else null


func equipped_id_in(slot: StringName) -> String:
	return String(equipment.get(slot, ""))


func gold_amount() -> int:
	return gold


## equipment_changed 的入站連線數（= 已接上裝備線的玩家數）。
## 測試輪詢用：玩家 _enter_hook 尾端才接線，測試要等它。
func equipment_hook_count() -> int:
	return equipment_changed.get_connections().size()


## 持有清单（id 排序稳定，UI 与测试用）
func owned_ids() -> Array:
	var out: Array = owned.keys()
	out.sort()
	return out


## 全部装备加值总和（未装备任何件＝全零，apply 端幂等）
func bonus_totals() -> Dictionary:
	var t := {
		"attack_mult_add": 0.0,
		"defense_add": 0.0,
		"max_hp_add": 0.0,
		"max_mana_add": 0.0,
		"mana_regen_add": 0.0,
	}
	for s in SLOTS:
		var it: Resource = equipped_in(s)
		if it == null:
			continue
		for k in t:
			t[k] += float(it.get(k))
	# 防御硬上限 0.7（70% 减伤封顶，多穿不免疫）
	t["defense_add"] = clampf(float(t["defense_add"]), 0.0, 0.7)
	return t


## 把加成套用到角色（呼叫端自律套自己看得见的栏位）。
## 玩家端实作在 PlayerController.apply_gear_bonuses。
func apply_to(target: Node) -> void:
	if target != null and target.has_method("apply_gear_bonuses"):
		target.call("apply_gear_bonuses", bonus_totals())


# ── 装备操作 ──────────────────────────────────────────────────────────

## 装备持有中的物品（同部位自动换下旧件）。回是否成功。
func equip(id: String) -> bool:
	var it: Resource = get_item(id)
	if it == null or not owned.has(id):
		return false
	var slot := String(it.get("slot"))
	if not SLOTS.has(StringName(slot)):
		push_warning("InventorySystem: %s 部位非法 (%s)" % [id, slot])
		return false
	equipment[StringName(slot)] = id
	equipment_changed.emit(StringName(slot), it)
	inventory_changed.emit()
	return true


## 卸下某部位（物品留在背包）。回是否成功。
func unequip(slot: StringName) -> bool:
	if equipment.get(slot, "") == "":
		return false
	equipment[slot] = ""
	equipment_changed.emit(slot, null)
	inventory_changed.emit()
	return true


## 金币进出（测试与未来商人用）。
func add_gold(n: int) -> void:
	if n == 0:
		return
	gold = maxi(0, gold + n)
	gold_changed.emit(gold)


## 放入一件物品（不可重复持有）。回是否新增。
func add_item(id: String) -> bool:
	var it: Resource = get_item(id)
	if it == null or owned.has(id):
		return false
	owned[id] = true
	inventory_changed.emit()
	return true


## 丢弃（#10 背包 UI 用；不可重复持有契约的逆向操作）。
## 装备中拒丢——卸下后才能丢。数值影响为零：丢的是未装备件，
## 战斗数值只认 equipment（apply_to 单点契约）。
func discard(id: String) -> bool:
	if not owned.has(id):
		return false
	for s in SLOTS:
		if equipment.get(s, "") == id:
			return false
	owned.erase(id)
	inventory_changed.emit()
	return true


## 掉落判定（公开函数供测试直测机率）：依 kind 抽一件，无掉落回 null。
## 已持有的不再进候选（不可重复取得契约）。
func roll_drop(kind: String) -> Resource:
	var candidates: Array = []
	var weights: Array[float] = []
	var total_w := 0.0
	var best := 0.0
	for id in items:
		var it: Resource = items[id]
		if owned.has(id):
			continue
		var c: float = it.drop_chance_for(kind)
		if c <= 0.0:
			continue
		best = maxf(best, c)
		candidates.append(it)
		var w: float = maxf(0.01, it.drop_weight)
		weights.append(w)
		total_w += w
	if candidates.is_empty():
		return null
	if drop_seed != null:
		_rng.seed = int(drop_seed)
	# 掷「掉不掉」：取候选中最高机率当掉落率（简单、可预测、.tres 可调）
	if _rng.randf() >= best:
		return null
	# 掷「掉哪件」：权重轮盘
	var pick := _rng.randf() * total_w
	for i in candidates.size():
		pick -= weights[i]
		if pick <= 0.0:
			return candidates[i]
	return candidates[candidates.size() - 1]


# ── 事件接线 ──────────────────────────────────────────────────────────

func _on_monster_died(m: Node, kind: String) -> void:
	var it: Resource = roll_drop(kind)
	if it == null:
		return
	var id := String(it.get("id"))
	if not add_item(id):
		return
	# 飘字反馈（游戏内禁 emoji，纯文字）。切区瞬间节点可能已不在。
	var ft := get_node_or_null("/root/FloatingTexts")
	if ft != null and m is Node3D and (m as Node3D).is_inside_tree():
		ft.call("popup_label", m, "获得：" + String(it.get("display_name")))


## #13 金币发放：任务交付即入账（QuestSystem.turn_in 只标 TURNED_IN，
## 钱在这里记——经济只有一个进账点）。
## ★ 信号契约：GameManager.quest_completed(quest_id) 只有一个参数。
func _on_quest_completed(quest_id: StringName) -> void:
	var qs := get_node_or_null("/root/QuestSystem")
	if qs == null:
		return
	# QuestSystem 目前只暴露 defs 字典（無 get_quest_def 存取子）；
	# Object.get() 對未知鍵回 null，防御式讀取，未來加存取子也不用改這裡
	var q: Resource = qs.get("defs").get(String(quest_id)) \
		if qs.get("defs") is Dictionary else null
	if q == null:
		return
	var reward := int(q.get("gold_reward"))
	if reward > 0:
		add_gold(reward)
		# 金币入账的即时反馈（飘在玩家头顶）。切区瞬间可能取不到。
		var pl := get_tree().get_first_node_in_group("player")
		var ft := get_node_or_null("/root/FloatingTexts")
		if pl is Node3D and ft != null and (pl as Node3D).is_inside_tree():
			ft.call("popup_label", pl, "+%d 金币" % reward)


# ── 存档往返（SaveSystem 经树取用）──────────────────────────────────

func snapshot() -> Dictionary:
	return {
		"gold": gold,
		"owned": owned.keys(),
		"equipment": equipment.duplicate(),
	}


## 整包覆写回填（缺栏＝维持开局态，呼叫端已守空 dict）。
## 时序契约：Main 读档路径先 restore（玩家 _enter_hook 之前），玩家
## _enter_hook 再 apply_to 自套一次。★ restore 只写账本、不 emit
## equipment_changed——此刻可能挂着上一局玩家的装备线（换区/回主选单
#  再进），先 emit 会把加成打到旧玩家与共享 stats 上（污染基准）。
## 新玩家由 apply_to 拿全套加成；空局无玩家，emit 也无意义。
## inventory_changed/gold_changed 只是 UI 通知，安全照发。
func restore(data: Dictionary) -> void:
	gold = int(data.get("gold", 0))
	gold_changed.emit(gold)
	owned.clear()
	for id in data.get("owned", []):
		var s := String(id)
		if items.has(s):
			owned[s] = true
	var raw: Variant = data.get("equipment", {})
	for s in SLOTS:
		var id := String(raw.get(s, "")) if raw is Dictionary else ""
		equipment[s] = id if owned.has(id) else ""
	inventory_changed.emit()
