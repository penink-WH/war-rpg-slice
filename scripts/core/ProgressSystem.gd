extends Node
## ProgressSystem — 等級／經驗／技能點 autoload（iter-41，checklist #13）。
##
## 定位（與 InventorySystem 同構的旁觀者）：
##  · 經驗入账：聽 GameManager 兩個增量訊號——
##    monster_died(m, kind)：殲滅怪 → 加該怪 stats.xp_reward（resources/
##      monsters/*.tres 是唯一数值来源）。
##    quest_completed(id)：交付任務 → 加 QuestSystem.defs[id].xp_reward。
##    兩條都是「殲滅/交付增量事件」，切區 free 的殭屍帳不會進來（同
##    QuestSystem 計數契約）；區外怪死亡經 take_offregion_kill 發同一訊號。
##  · 升级：等级 1–10。曲線与每級成長量全部在
##    resources/progress/Growth.tres（分層鐵律：代碼零平衡数値）。
##    升一級＝HP/MP 上限 += hp_per_level/mana_per_level（並立刻補上這段
##    新上限）、攻擊 += attack_mult_per_level（乘算）、技能點 += 1。
##  · 技能點：spend_point(kind) 花點——attack＝攻擊乘算、vitality＝HP 上限、
##    spirit＝MP 上限。每筆增量同样来自 Growth.tres。
##  · 属性落點：stats（CharacterStats，Player.tres 實例）與玩家 max_mana，
##    經玩家自接 level_changed 訊號呼叫 apply_level_bonuses()。
##    ★ 與裝備加成的疊加順序天然正確：玩家端装备線是
##    「基準 + 装备加成」覆寫式，本系統先改 stats 基準，装备線下一幀
##    比對時發現基準變了就重套（新上限不會被装备覆寫吞掉，實測在
##    progress_test 第 8 段）。
##  · 存档：snapshot()/restore()，SaveSystem 經樹取用（QuestSystem 慣例）。
##    restore 只寫账本不 emit——同 InventorySystem 的換局污染防呆。

signal level_changed(level: int, points: int)
signal xp_changed(xp: int, xp_need: int)
signal point_spent(kind: StringName, level: int)
## 已花技能點總覽改變（kind → 累計量）。玩家端 apply_level_bonuses 連線
## 重套：花點、讀檔回填都經此訊號通知所有在場玩家（殭屍線冪等重套無害）。
signal spent_changed(spent: Dictionary)

const GROWTH_PATH := "res://resources/progress/Growth.tres"

var growth: Resource = null
var level := 1
var xp := 0
var points := 0
## 已花技能點累計（kind → 量）。進存檔（snapshot），讀檔回填後由
## spent_changed 通知玩家重套——玩家端的 _spent 只反映「本實例聽到的」。
var spent := {"attack": 0.0, "vitality": 0.0, "spirit": 0.0}


func _ready() -> void:
	growth = load(GROWTH_PATH)
	if growth == null:
		push_warning("ProgressSystem: 缺少 %s，成長系統停用" % GROWTH_PATH)
		return
	var gm := get_node_or_null("/root/GameManager")
	if gm != null:
		gm.monster_died.connect(_on_monster_died)
		gm.quest_completed.connect(_on_quest_completed)


## 只由既有玩家调用（新玩家進場時本系統已是当前等级，玩家
## _enter_hook 自行 apply_level_bonuses，不需要訊號）。
## ★ 只加不減：同一玩家重複註冊先斷舊線（殭屍玩家由 is_connected
## 守門後自行 free，連線隨實例消亡）。
func register_player(p: Node) -> void:
	var cb := Callable(p, "apply_level_bonuses")
	if is_connected("level_changed", cb):
		return
	level_changed.connect(cb)
	# 新玩家掛上來的當下補發一次技能點總覽（覆蓋「花點在前、玩家就緒在
	# 後」的順序；玩家端套用的是整包帳，冪等無害）。
	spent_changed.emit(spent.duplicate())


## ── 入账 ─────────────────────────────────────────────────────────

func _on_monster_died(m: Node, _kind: String) -> void:
	if growth == null or m == null or not is_instance_valid(m):
		return
	var st: Variant = m.get("stats")
	if st == null:
		return
	var reward := int(st.get("xp_reward"))
	if reward > 0:
		add_xp(reward)


func _on_quest_completed(quest_id: StringName) -> void:
	if growth == null:
		return
	var qs := get_node_or_null("/root/QuestSystem")
	if qs == null:
		return
	var defs: Variant = qs.get("defs")
	var q: Resource = defs.get(String(quest_id), null) if defs is Dictionary else null
	if q == null:
		return
	var reward := int(q.get("xp_reward"))
	if reward > 0:
		add_xp(reward)


## 加經驗（可連升多級）。封頂後繼續記帳（xp 是成就值），但不再升级
## 也不再给点——10 级是 #13 的等级上限契约。
func add_xp(n: int) -> void:
	if growth == null or n <= 0:
		return
	xp += n
	var leveled := false
	while level < max_level() and xp >= xp_to_next():
		xp -= xp_to_next()
		level += 1
		points += 1
		leveled = true
	xp_changed.emit(xp, xp_to_next())
	if leveled:
		_level_up_effects()
		level_changed.emit(level, points)


## 升级的瞬间效果：上限抬高＋等量治疗（玩家端）。
func _level_up_effects() -> void:
	var pl := get_tree().get_first_node_in_group("player")
	if pl != null and pl.has_method("on_level_up"):
		pl.call("on_level_up",
			float(growth.get("hp_per_level")), float(growth.get("mana_per_level")))
	var ft := get_node_or_null("/root/FloatingTexts")
	if ft != null and pl != null and (pl as Node).is_inside_tree():
		ft.call("popup_label", pl, "升级！等级 %d" % level)


## ── 查询 ─────────────────────────────────────────────────────────

func max_level() -> int:
	return int(growth.get("max_level")) if growth != null else 1


## 升到下一级所需經驗（曲線在 .tres，代码零数値）
func xp_to_next() -> int:
	if growth == null:
		return 0
	var curve: Array = growth.get("xp_curve")
	var idx := clampi(level - 1, 0, curve.size() - 1)
	return int(curve[idx])


## HUD 用：升到满级所需的累计总经验（封顶后 xp_need 显示这个）
func xp_total_for_max() -> int:
	if growth == null:
		return 0
	var total := 0
	for v in (growth.get("xp_curve") as Array):
		total += int(v)
	return total


## 当前累计进度（HUD：「EXP a/b」或封顶「MAX」）
func xp_display() -> String:
	if level >= max_level():
		return "EXP %d / MAX" % xp
	return "EXP %d / %d" % [xp, xp_to_next()]


## ── 技能点 ───────────────────────────────────────────────────────

func spend_point(kind: StringName) -> bool:
	if growth == null or points <= 0:
		return false
	var amount := 0.0
	match kind:
		&"attack":
			amount = float(growth.get("attack_mult_per_point"))
		&"vitality":
			amount = float(growth.get("hp_per_point"))
		&"spirit":
			amount = float(growth.get("mana_per_point"))
		_:
			return false
	if amount <= 0.0:
		return false
	points -= 1
	spent[kind] = float(spent.get(kind, 0.0)) + amount
	point_spent.emit(kind, level)
	spent_changed.emit(spent.duplicate())
	return true


## ── 存档（SaveSystem 经树取用）──────────────────────────────────

func snapshot() -> Dictionary:
	return {"level": level, "xp": xp, "points": points, "spent": spent.duplicate()}


## 整包回填（缺栏＝维持开局态）。只写账本不 emit：換局時掛著的可能是
## 上一局玩家的訊號線（同 InventorySystem.restore 防呆）。新玩家
## _enter_hook 讀本系統当前等级自套。
func restore(data: Dictionary) -> void:
	level = clampi(int(data.get("level", 1)), 1, max_level())
	xp = maxi(0, int(data.get("xp", 0)))
	points = maxi(0, int(data.get("points", 0)))
	var sv: Variant = data.get("spent", {})
	spent = {
		"attack": float(sv.get("attack", 0.0)) if sv is Dictionary else 0.0,
		"vitality": float(sv.get("vitality", 0.0)) if sv is Dictionary else 0.0,
		"spirit": float(sv.get("spirit", 0.0)) if sv is Dictionary else 0.0,
	}
	# 回填後補發一次總覽：在場玩家（含讀檔流程重建後的新玩家，其 _ready
	# 掛線時讀到的就是回填值）照訊號覆寫式重套。
	spent_changed.emit(spent.duplicate())
	# ★ 回填後補發一次 level_changed：本函式只在「玩家進場之後」才被
	# 呼叫（Main._ready 協程），掛線玩家若只靠 _enter_hook 自套，讀到的
	# 是回填前的 level=1——账本回填了、屬性卻留在 1 級（實測讀檔局
	# max_hp=120）。emit 對掛著殭屍線的換局情境同樣冪等（覆寫式套用、
	# 目標值只由账本決定），同 add_xp 的收斂契約。
	level_changed.emit(level, points)
