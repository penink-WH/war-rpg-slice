extends Control
## 背包面板（iter-40，checklist #10）：暂停菜单「背包」按钮打开，Tab/Esc 关闭。
## 功能：裝備／卸下／比較（未穿件顯示相對當前部位的數值差）／丟棄／金币。
## 實作：純程式建構 Control（本專案 UI 慣例，見 HUD.tscn 亦為 StyleBox 繪製），
## 遊戲內禁 emoji——物品列用稀有度配色＋部位首字（武/護/飾），名稱全部文字。
##
## 暫停模型：打開時 GameManager.set_paused(true)＋WHEN_PAUSED（同 PauseMenu）。
## 位置：由 PauseMenu 掛在其 CanvasLayer 內（WHEN_PAUSED 繼承）；Dialogue
## 是 ALWAYS 覆蓋層，對話中靠 DialogueSystem 的互斥閘擋 Tab。
## 邊界：只讀寫 InventorySystem 賬本；戰鬥數值由 equipment_changed 訊號鏈
## （PlayerController.apply_gear_bonuses 單點）負責，本檔案零數值。

signal closed

## 稀有度配色（禁 emoji：列表/详情用颜色分级）
const RARITY_COLORS := [
	Color(0.75, 0.72, 0.66),   # COMMON 普通：布衣灰
	Color(0.45, 0.78, 0.45),   # UNCOMMON 精良：苔绿
	Color(0.55, 0.55, 0.95),   # RARE 稀有：靛蓝
]
const SLOT_NAMES := {&"weapon": "武器", &"armor": "护甲", &"trinket": "饰品"}
const SLOT_TAGS := {&"weapon": "武", &"armor": "护", &"trinket": "饰"}
const STAT_LABELS := {
	&"attack_mult_add": "攻击",
	&"defense_add": "防御",
	&"max_hp_add": "生命",
	&"max_mana_add": "魔力",
	&"mana_regen_add": "回魔",
}

var _inv: Node = null
var _panel: Panel = null
var _gold_label: Label = null
var _hint_label: Label = null
var _equip_rows := {}          # slot -> [name_label, stats_label, unequip_btn]
var _item_list: VBoxContainer = null
var _detail_name: Label = null
var _detail_slot: Label = null
var _detail_desc: Label = null
var _detail_stats: Label = null
var _detail_compare: Label = null
var _equip_btn: Button = null
var _discard_btn: Button = null
var _selected := ""
var _fonts: Font = null


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_WHEN_PAUSED
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	# ★ 互斥：Dialogue（process_mode=ALWAYS，暂停之上的覆盖层）开着时
	# 本面板不开——open_panel 里查对话闸。
	_inv = get_node_or_null("/root/InventorySystem")
	_build_ui()
	_refresh()
	if _inv != null:
		_inv.connect("inventory_changed", _refresh)
		_inv.connect("gold_changed", _refresh)
	# 打开由调用方负责（PauseMenu 的按钮）；本节点默认隐藏
	visible = false


func _unhandled_input(event: InputEvent) -> void:
	if not visible:
		return
	if event.is_action_pressed("ui_cancel"):
		close_panel()
		get_viewport().set_input_as_handled()
		return
	if event.is_action_pressed("inventory"):
		close_panel()
		get_viewport().set_input_as_handled()


func is_open() -> bool:
	return visible


func open_panel() -> void:
	# 对话中不开背包（Dialogue 是 ALWAYS 层、会跟面板抢输入；挂在
	# WorldDirector 下，跨树直取，不依赖群組）
	var dlg := get_tree().root.find_child("DialogueSystem", true, false)
	if dlg != null and bool(dlg.call("is_open")):
		return
	GameManager.set_paused(true)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	visible = true
	_refresh()


func close_panel() -> void:
	visible = false
	# 关面板即清丢弃确认态（重开必须重新二次确认）
	_discard_pending = ""
	if _discard_btn != null:
		_discard_btn.text = "丢弃"
	# 背包是从暂停菜单打开的话，暂停状态交还给暂停菜单（关背包不解暂停）
	var pm := get_parent()
	if pm != null and pm.has_method("pause_menu_shown") and bool(pm.call("pause_menu_shown")):
		GameManager.set_paused(true)
		return
	GameManager.set_paused(false)
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	closed.emit()


# ── UI 建构 ───────────────────────────────────────────────────────────

func _build_ui() -> void:
	_fonts = load("res://assets/fonts/NotoSansTC.ttf")
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(root)

	_panel = Panel.new()
	_panel.set_anchors_preset(Control.PRESET_CENTER)
	_panel.custom_minimum_size = Vector2(920, 560)
	_panel.position = Vector2(-460, -280)
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color(0.09, 0.08, 0.1, 0.95)
	bg.border_color = Color(0.55, 0.45, 0.28, 0.9)
	bg.set_border_width_all(2)
	bg.set_corner_radius_all(6)
	bg.shadow_color = Color(0, 0, 0, 0.5)
	bg.shadow_size = 14
	_panel.add_theme_stylebox_override("panel", bg)
	root.add_child(_panel)

	var title := _label("背包", 26)
	title.position = Vector2(24, 14)
	_panel.add_child(title)

	_gold_label = _label("", 16)
	_gold_label.position = Vector2(24, 48)
	_gold_label.add_theme_color_override("font_color", Color(0.9, 0.78, 0.4))
	_panel.add_child(_gold_label)

	# 左栏：已装备 3 部位
	var eq_title := _label("已装备", 17)
	eq_title.position = Vector2(24, 84)
	_panel.add_child(eq_title)
	var y := 112.0
	for s in InventorySystem_slots():
		var row := HBoxContainer.new()
		row.position = Vector2(24, y)
		row.add_theme_constant_override("separation", 10)
		_panel.add_child(row)
		var swatch := ColorRect.new()
		swatch.custom_minimum_size = Vector2(34, 34)
		swatch.color = Color(0.2, 0.19, 0.22)
		row.add_child(swatch)
		var names := VBoxContainer.new()
		names.custom_minimum_size = Vector2(210, 34)
		row.add_child(names)
		var nlab := _label(String(SLOT_NAMES[s]) + "：—", 14)
		names.add_child(nlab)
		var slab := _label("", 12)
		slab.add_theme_color_override("font_color", Color(0.62, 0.6, 0.56))
		names.add_child(slab)
		var ubtn := _button("卸下", 90)
		ubtn.pressed.connect(_on_unequip_pressed.bind(s))
		row.add_child(ubtn)
		_equip_rows[s] = [nlab, slab, ubtn, swatch]
		y += 56.0

	_hint_label = _label("Tab / Esc 关闭", 12)
	_hint_label.position = Vector2(24, 524)
	_hint_label.add_theme_color_override("font_color", Color(0.55, 0.53, 0.5))
	_panel.add_child(_hint_label)

	# 中栏：持有清单（可滚动）
	var scroll := ScrollContainer.new()
	scroll.position = Vector2(310, 84)
	scroll.custom_minimum_size = Vector2(250, 420)
	scroll.size = Vector2(250, 420)
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	_panel.add_child(scroll)
	_item_list = VBoxContainer.new()
	_item_list.add_theme_constant_override("separation", 4)
	_item_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(_item_list)

	# 右栏：详情＋比较＋操作
	var det_y := 84.0
	_detail_name = _label("", 18)
	_detail_name.position = Vector2(580, det_y)
	_panel.add_child(_detail_name)
	_detail_slot = _label("", 13)
	_detail_slot.position = Vector2(580, det_y + 30)
	_detail_slot.add_theme_color_override("font_color", Color(0.62, 0.6, 0.56))
	_panel.add_child(_detail_slot)
	_detail_desc = _label("", 13)
	_detail_desc.position = Vector2(580, det_y + 54)
	_detail_desc.custom_minimum_size = Vector2(312, 84)
	_detail_desc.size = Vector2(312, 84)
	_detail_desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_detail_desc.add_theme_color_override("font_color", Color(0.75, 0.72, 0.66))
	_panel.add_child(_detail_desc)
	_detail_stats = _label("", 13)
	_detail_stats.position = Vector2(580, det_y + 148)
	_detail_stats.custom_minimum_size = Vector2(312, 120)
	_detail_stats.size = Vector2(312, 120)
	_detail_stats.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_panel.add_child(_detail_stats)
	_detail_compare = _label("", 13)
	_detail_compare.position = Vector2(580, det_y + 276)
	_detail_compare.custom_minimum_size = Vector2(312, 110)
	_detail_compare.size = Vector2(312, 110)
	_detail_compare.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_panel.add_child(_detail_compare)

	_equip_btn = _button("装备", 140)
	_equip_btn.position = Vector2(580, 436)
	_equip_btn.pressed.connect(_on_equip_pressed)
	_panel.add_child(_equip_btn)
	_discard_btn = _button("丢弃", 140)
	_discard_btn.position = Vector2(734, 436)
	_discard_btn.pressed.connect(_on_discard_pressed)
	_panel.add_child(_discard_btn)
	# 丢弃二次确认：第一次点击进入「再点一次确认」态
	_discard_btn.add_theme_color_override("font_color", Color(0.95, 0.6, 0.5))

	_refresh()


## autoload SLOTS 经树取（--script 模式 class_name 不在命名空间的惯例：
## 本文件运行时是 autoload 子节点，但保持与 SaveSystem 相同的取法）
func InventorySystem_slots() -> Array:
	if _inv != null:
		return Array(_inv.get("SLOTS"))
	return [&"weapon", &"armor", &"trinket"]


func _label(text: String, size: int) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	if _fonts != null:
		l.add_theme_font_override("font", _fonts)
	return l


func _button(text: String, w: float) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(w, 30)
	if _fonts != null:
		b.add_theme_font_override("font", _fonts)
	return b


# ── 刷新 ─────────────────────────────────────────────────────────────

func _refresh(_a: Variant = null) -> void:
	if _inv == null or _panel == null:
		return
	_gold_label.text = "金币：%d" % int(_inv.call("gold_amount"))
	# 已装备列
	for s in _equip_rows:
		var it: Resource = _inv.call("equipped_in", s)
		var row: Array = _equip_rows[s]
		if it == null:
			row[0].text = "%s：—" % SLOT_NAMES[s]
			row[1].text = ""
			row[2].disabled = true
			row[3].color = Color(0.2, 0.19, 0.22)
		else:
			row[0].text = "%s：%s" % [SLOT_NAMES[s], String(it.get("display_name"))]
			row[1].text = _stats_line(it)
			row[2].disabled = false
			row[3].color = _rarity_color(it)
	_rebuild_list()
	_refresh_detail()


func _rebuild_list() -> void:
	for c in _item_list.get_children():
		c.queue_free()
	var ids: Array = _inv.call("owned_ids")
	if ids.is_empty():
		var empty := _label("暂无物品\n击败怪物有机会获得战利品", 13)
		empty.add_theme_color_override("font_color", Color(0.55, 0.53, 0.5))
		_item_list.add_child(empty)
		return
	for id in ids:
		var it: Resource = _inv.call("get_item", String(id))
		if it == null:
			continue
		var btn := Button.new()
		btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
		btn.custom_minimum_size = Vector2(246, 34)
		btn.text = "  %s  %s" % [SLOT_TAGS[it.get("slot")], String(it.get("display_name"))]
		if _fonts != null:
			btn.add_theme_font_override("font", _fonts)
		btn.add_theme_font_size_override("font_size", 13)
		btn.add_theme_color_override("font_color", _rarity_color(it))
		var equipped := String(_inv.call("equipped_id_in", it.get("slot"))) == String(id)
		if equipped:
			btn.text += "（已装备）"
			btn.add_theme_color_override("font_color", Color(0.95, 0.85, 0.5))
		btn.pressed.connect(_select.bind(String(id)))
		_item_list.add_child(btn)


func _refresh_detail() -> void:
	var it: Resource = _inv.call("get_item", _selected) if _selected != "" else null
	if it == null:
		_detail_name.text = ""
		_detail_slot.text = ""
		_detail_desc.text = ""
		_detail_stats.text = "选择一件物品查看详情"
		_detail_compare.text = ""
		_equip_btn.disabled = true
		_discard_btn.disabled = true
		return
	_detail_name.text = String(it.get("display_name"))
	_detail_name.add_theme_color_override("font_color", _rarity_color(it))
	_detail_slot.text = "%s · %s" % [String(SLOT_NAMES[it.get("slot")]), it.call("rarity_name")]
	_detail_desc.text = String(it.get("description"))
	_detail_stats.text = _stats_block(it)
	_detail_compare.text = _compare_block(it)
	var equipped := String(_inv.call("equipped_id_in", it.get("slot"))) == _selected
	_equip_btn.disabled = equipped
	_equip_btn.text = "已装备" if equipped else "装备"
	_discard_btn.disabled = equipped
	_discard_btn.text = "丢弃" if not equipped else "穿着中不可丢弃"


# ── 比较（#10 契约：未穿件 vs 当前部位已穿件）────────────────────────

func _stat_signed(k: StringName, v: float) -> String:
	# 攻击/回魔是比率或小数、生命/魔力/防御是整数量级——统一带正负号显示
	if k == &"attack_mult_add":
		return "%+.0f%%" % (v * 100.0)
	if k == &"defense_add":
		return "%+.0f%%" % (v * 100.0)
	if k == &"mana_regen_add":
		return "%+.1f/秒" % v
	return "%+d" % int(round(v))


func _stats_line(it: Resource) -> String:
	var parts: Array[String] = []
	for k in STAT_LABELS:
		var v: float = float(it.get(k))
		if not is_zero_approx(v):
			parts.append("%s %s" % [STAT_LABELS[k], _stat_signed(k, v)])
	return " · ".join(parts)


func _stats_block(it: Resource) -> String:
	var lines: Array[String] = ["属性："]
	for k in STAT_LABELS:
		var v: float = float(it.get(k))
		if not is_zero_approx(v):
			lines.append("%s %s" % [STAT_LABELS[k], _stat_signed(k, v)])
	if lines.size() == 1:
		lines.append("（无战斗加成）")
	return "\n".join(lines)


## 相对当前同部位已穿件的差值。空部位＝相对空手（全部自身加值）。
func _compare_block(it: Resource) -> String:
	var cur: Resource = _inv.call("equipped_in", it.get("slot"))
	if cur != null and String(cur.get("id")) == _selected:
		return ""
	var lines: Array[String] = []
	lines.append("对比：%s" % (String(cur.get("display_name")) if cur != null else "空"))
	var any := false
	for k in STAT_LABELS:
		var delta: float = float(it.get(k)) - (float(cur.get(k)) if cur != null else 0.0)
		if is_zero_approx(delta):
			continue
		any = true
		# 涨绿跌红用 RichTextLabel 才有颜色；Label 会把标记原样显示——踩坑
		var col := "8fd66e" if delta > 0.0 else "e5805c"
		lines.append("[color=#%s]%s %s[/color]" % [
			col, STAT_LABELS[k], _stat_signed(k, delta)])
	if not any:
		lines.append("（与当前相同）")
	return "\n".join(lines)


func _rarity_color(it: Resource) -> Color:
	return RARITY_COLORS[clampi(int(it.get("rarity")), 0, RARITY_COLORS.size() - 1)]


# ── 操作 ─────────────────────────────────────────────────────────────

func _select(id: String) -> void:
	_selected = id
	_discard_pending = ""
	_refresh_detail()


func _on_equip_pressed() -> void:
	if _selected != "" and _inv != null:
		_inv.call("equip", _selected)
		# equipment_changed → 玩家 apply_gear_bonuses；inventory_changed → _refresh


func _on_unequip_pressed(slot: StringName) -> void:
	if _inv != null:
		_inv.call("unequip", slot)


## 丢弃二次确认（不可逆操作防误触）：第一次变「确认丢弃？」，4 秒内再点才丢。
var _discard_pending := ""
var _discard_timer := 0.0


func _on_discard_pressed() -> void:
	if _selected == "" or _inv == null:
		return
	var equipped := String(_inv.call("equipped_id_in",
		_inv.call("get_item", _selected).get("slot"))) == _selected
	if equipped:
		return
	if _discard_pending != _selected:
		_discard_pending = _selected
		_discard_timer = 4.0
		_discard_btn.text = "确认丢弃？"
		return
	# 真丢弃：丢的是未装备件（数值零影响，数据层再兜一层装备中拒丢）。
	# 飘字反馈（禁 emoji、纯文字）；切区瞬间取不到就安静跳过。
	if bool(_inv.call("discard", _selected)):
		var ft := get_node_or_null("/root/FloatingTexts")
		var pl := get_tree().get_first_node_in_group("player")
		if ft != null and pl is Node3D and (pl as Node3D).is_inside_tree():
			ft.call("popup_label", pl, "已丢弃")
		_selected = ""
		_discard_pending = ""
		_discard_btn.text = "丢弃"


func _process(delta: float) -> void:
	# 只在开着且有未确认完的丢弃时才计时（关闭面板即清确认态）
	if _discard_pending == "":
		return
	_discard_timer -= delta
	if _discard_timer <= 0.0:
		_discard_pending = ""
		if _discard_btn != null:
			_discard_btn.text = "丢弃"
