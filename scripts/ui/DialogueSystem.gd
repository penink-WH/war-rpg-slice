extends CanvasLayer
## 對話系統（iter-36）：打字機文字＋分支選項。
##
## 位置：掛 WorldDirector 下（跨區單例，切區不拆）。process_mode 用
## PROCESS_MODE_ALWAYS＋自管 pause：對話時 get_tree().paused=true，
## 戰鬥/玩家全部凍結，本 UI 照跑（同暫停選單慣例）。
##
## 任務轉接（iter-37）：open_dialogue 前會用 npc_quest_hook(def, npc_id,
## state) 重組樹（不髒寫回 .tres），NPC 隨任務狀態換台詞；選項 metadata
## 帶 "quest:<id>:accept|turnin" 時，確認該選項先執行任務動作再继续。
##
## 輸入契約（桌面＋觸控同一條路徑，觸控按鈕直接呼叫 public 方法）：
## - 打字機播放中：interact/click/任何點擊 → 直接顯示全文
## - 全文後有 choices：滑鼠點選項；鍵盤 ↑/↓（ui_up/ui_down）選，
##   interact（E）或點擊確認。選項 focus 高亮，預設第一項。
## - 全文後無 choices：interact/click → 下一節點或結束。
## - ESC（ui_cancel）→ 隨時關閉。
## 對話樹契約見 NpcDef.gd 頂部（起點固定 "start"）。

signal dialogue_started(npc_id: StringName)
signal dialogue_finished(npc_id: StringName)
## 選項带 quest metadata 且動作成功執行後發射（HUD 等旁觀者用；
## 動作執行由 DialogueSystem 直連 /root/QuestSystem，失敗不發）
signal quest_action(quest_id: String, action: String)

const TYPE_SPEED := 34.0  # 字/秒

## 選項 metadata 前綴契約："quest:<id>:accept" / "quest:<id>:turnin"
const QUEST_META_PREFIX := "quest:"

var npc_id: StringName = &""
var _tree_data := {}
var _node_id := ""
var _full_text := ""
var _typed := 0
var _typing := false
var _choices_now: Array = []

var _panel: Panel = null
var _name_label: Label = null
var _text_label: RichTextLabel = null
var _choices_box: VBoxContainer = null
var _hint: Label = null
var _fonts: Font = null
var _player: Node = null


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	layer = 20
	_build_ui()
	visible = false


func _build_ui() -> void:
	_fonts = load("res://assets/fonts/NotoSansTC.ttf")
	_panel = Panel.new()
	_panel.name = "DialoguePanel"
	_panel.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	_panel.offset_left = 60
	_panel.offset_right = -60
	_panel.offset_top = -230
	_panel.offset_bottom = -40
	_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_panel)

	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.06, 0.05, 0.08, 0.92)
	style.border_color = Color(0.75, 0.62, 0.32, 0.9)
	style.set_border_width_all(2)
	style.set_content_margin_all(18)
	_panel.add_theme_stylebox_override("panel", style)

	_name_label = Label.new()
	_name_label.add_theme_font_size_override("font_size", 22)
	_name_label.add_theme_color_override("font_color", Color(0.95, 0.82, 0.45))
	_name_label.position = Vector2(20, 10)
	_panel.add_child(_name_label)

	_text_label = RichTextLabel.new()
	_text_label.position = Vector2(20, 44)
	_text_label.size = Vector2(760, 96)
	_text_label.add_theme_font_size_override("normal_font_size", 19)
	_text_label.scroll_active = false
	_panel.add_child(_text_label)

	_choices_box = VBoxContainer.new()
	_choices_box.position = Vector2(20, 142)
	_choices_box.size = Vector2(760, 60)
	_choices_box.add_theme_constant_override("separation", 4)
	_panel.add_child(_choices_box)

	_hint = Label.new()
	_hint.text = "E 繼續 · Esc 離開"
	_hint.add_theme_font_size_override("font_size", 13)
	_hint.add_theme_color_override("font_color", Color(1, 1, 1, 0.45))
	_hint.anchor_right = 1.0
	_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_hint.position = Vector2(0, 2)
	_panel.add_child(_hint)

	if _fonts != null:
		_name_label.add_theme_font_override("font", _fonts)
		_text_label.add_theme_font_override("normal_font", _fonts)
		_hint.add_theme_font_override("font", _fonts)


## NPC／觸控列舉呼叫。回傳是否成功開啟（重複呼叫直接忽略）。
func open_dialogue(npc_def: Resource, from_npc: Node3D = null) -> bool:
	if visible:
		return false
	var npc_id := String(npc_def.get("id"))
	var tdata: Variant = npc_def.get("dialogue")
	var has_static := tdata is Dictionary and not (tdata as Dictionary).is_empty() \
		and (tdata as Dictionary).has("start")
	var qs := get_node_or_null("/root/QuestSystem")
	var dyn: Variant = null
	if qs != null and qs.has_method("npc_dialogue"):
		dyn = qs.call("npc_dialogue", npc_def)
	var dyn_ok := dyn is Dictionary and not (dyn as Dictionary).is_empty()
	if not has_static and not dyn_ok:
		# 既無靜態樹、又沒有可派/可交的任務 → 不开口
		push_warning("DialogueSystem: " + String(npc_def.id) + " 無可用對話樹")
		return false
	npc_id = npc_def.id
	# 只讀不改：複製後附註說話人名（節點 speaker 省略時的預設），
	# 不可寫回 .tres——ResourceLoader 快取同一實例，髒寫會跨局殘留
	var tcopy := {}
	if has_static:
		tcopy = (tdata as Dictionary).duplicate(true)
		if dyn_ok:
			# 任務掛鉤覆蓋（iter-37）：QuestSystem 依任務狀態生成含派工/
			# 交付選項的樹。呼叫失敗/無覆蓋沿用原樹——對話對任務系統
			# 零硬依賴。用 call（非靜態解析）：--script 測試模式下
			# class_name 不在命名空間
			tcopy = (dyn as Dictionary).duplicate(true)
	else:
		tcopy = (dyn as Dictionary).duplicate(true)
	tcopy["__speaker__"] = String(npc_def.display_name)
	_tree_data = tcopy
	# 對話中凍結世界（同暫停選單路徑），本 UI ALWAYS 照跑
	_set_paused(true)
	visible = true
	_player = get_tree().get_first_node_in_group("player")
	if from_npc != null and _player != null:
		from_npc.call("face_player", _player)
	dialogue_started.emit(npc_id)
	_goto("start")
	_grab_first_focus()
	return true


## 暫停開關（--script 測試模式 root 是 Window、沒有 SceneTree.paused，
## 直接賦值靜默失敗。統一走 _set_paused()：有 hook 用 hook，無 hook 走
## 原生 get_tree().paused——測試注入替身驗收暫停契約）
## ★ 測試注入的 signal 型 Callable 不能直接 .call(v)：Godot 4.8 對
## signal Method 的 call 走 C++ emit_signal 路徑會丟參數（實測
## "Expected 1 argument(s)"）。統一經 emit_signal 喚醒（對 signal 與
## 普通 method 的 Method 都正確傳參）。
func _set_paused(v: bool) -> void:
	# 測試替身：meta "pause_spy"（Object）→ 直接呼叫其 set_paused_test。
	# 為什麼不用 Callable hook：signal 型 Callable 的 .call(v) 在 4.8 走
	# C++ emit_signal 路徑會丟參數（實測 "Expected 1 argument(s)"）；
	# 直接方法呼叫走 GDScript 分派，零歧義
	if has_meta("pause_spy"):
		var spy: Object = get_meta("pause_spy")
		if spy != null and spy.has_method("set_paused_test"):
			spy.call("set_paused_test", v)
			return
	get_tree().paused = v


func close_dialogue() -> void:
	if not visible:
		return
	visible = false
	_typing = false
	_choices_now = []
	for c in _choices_box.get_children():
		c.queue_free()
	_set_paused(false)
	dialogue_finished.emit(npc_id)


func is_open() -> bool:
	return visible


## 觸控「確認/下一句」按鈕
func ui_confirm() -> void:
	_advance()


func is_typing() -> bool:
	return _typing


func choice_count() -> int:
	return _choices_now.size()


func focus_choice(i: int) -> void:
	var kids := _choices_box.get_children()
	var btns: Array = []
	for k in kids:
		if k is Button:
			btns.append(k)
	if btns.is_empty():
		return
	var idx := wrapi(i, 0, btns.size())
	(btns[idx] as Button).grab_focus()


func _goto(node_id: String) -> void:
	var node: Dictionary = _tree_data.get(node_id, {})
	if node.is_empty():
		close_dialogue()
		return
	_node_id = node_id
	var speaker: String = String(node.get("speaker", ""))
	if speaker == "":
		# speaker 省略＝用 NPC 本名（由 def 帶；open 時記在 meta）
		speaker = String(_tree_data.get("__speaker__", speaker))
	_name_label.text = speaker
	_full_text = String(node.get("text", ""))
	_typed = 0
	_typing = true
	_text_label.visible_characters = 0
	_text_label.text = _full_text
	for c in _choices_box.get_children():
		c.queue_free()
	_choices_now = node.get("choices", [])
	_hint.visible = true
	_render_choices(false)


func _process(delta: float) -> void:
	if not visible or not _typing:
		return
	_typed = minf(_typed + TYPE_SPEED * delta, float(_full_text.length()))
	var n := int(_typed)
	_text_label.visible_characters = n
	if n >= _full_text.length():
		_typing = false
		_render_choices(true)


func _render_choices(enabled: bool) -> void:
	for c in _choices_box.get_children():
		c.queue_free()
	if not enabled or _choices_now.is_empty():
		return
	for i in _choices_now.size():
		var ch: Dictionary = _choices_now[i]
		var btn := Button.new()
		btn.text = "　" + String(ch.get("text", "……"))
		btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
		btn.focus_mode = Control.FOCUS_ALL
		btn.add_theme_font_size_override("font_size", 17)
		if _fonts != null:
			btn.add_theme_font_override("font", _fonts)
		var next_id := String(ch.get("next", ""))
		var meta := String(ch.get("meta", ""))
		btn.pressed.connect(_on_choice.bind(next_id, meta))
		_choices_box.add_child(btn)


func _on_choice(next_id: String, meta: String = "") -> void:
	# 任務選項（iter-37）：metadata "quest:<id>:accept|turnin" →
	# 先執行任務動作（QuestSystem 自帶階段閘門，失敗也不阻斷對話），
	# 再继续走對話樹
	if meta.begins_with(QUEST_META_PREFIX):
		var parts := meta.substr(QUEST_META_PREFIX.length()).split(":")
		if parts.size() == 2:
			var qid := String(parts[0])
			var act := String(parts[1])
			var ok := false
			var qs := get_node_or_null("/root/QuestSystem")
			if qs != null:
				ok = bool(qs.call(
					"accept" if act == "accept" else "turn_in", qid))
				# ★ 必須先讀台詞再 _goto：本函式開頭捕的 node 是舊節點
				# dict，之後改它的 text 不會進到顯示；正確順序＝動作完成
				# → 取覆蓋台詞 → 改「下一節點」的 dict → 才 _goto 渲染
				var t: String = qs.call("quest_node_text", qid, act, ok)
				if t != "" and next_id != "":
					var nxt: Dictionary = _tree_data.get(next_id, {})
					nxt["text"] = t
			if ok:
				quest_action.emit(qid, act)
	if next_id == "":
		close_dialogue()
	else:
		_goto(next_id)
	_grab_first_focus()


func _grab_first_focus() -> void:
	# 觸控模式（mobile feature）不抓鍵盤 focus：沒有鍵盤可 focus，
	# 且 grab_focus 會搶走觸控視覺焦點
	if OS.has_feature("mobile"):
		return
	var kids := _choices_box.get_children()
	for k in kids:
		if k is Button:
			(k as Button).grab_focus()
			return


func _advance() -> void:
	if _typing:
		# 快進：直接全文
		_typed = _full_text.length()
		_text_label.visible_characters = int(_typed)
		_typing = false
		_render_choices(true)
		_grab_first_focus()
		return
	if _choices_now.is_empty():
		var node: Dictionary = _tree_data.get(_node_id, {})
		var next_id := String(node.get("next", ""))
		if next_id == "":
			close_dialogue()
		else:
			_goto(next_id)
	# 有选项时不吃「繼續」——必須選一個（防呆：避免誤觸跳過分支）


func _unhandled_input(event: InputEvent) -> void:
	if not visible:
		return
	if event.is_action_pressed("ui_cancel"):
		close_dialogue()
		get_viewport().set_input_as_handled()
		return
	if event.is_action_pressed("ui_up"):
		focus_choice(_focused_index() - 1)
		get_viewport().set_input_as_handled()
		return
	if event.is_action_pressed("ui_down"):
		focus_choice(_focused_index() + 1)
		get_viewport().set_input_as_handled()
		return
	if event.is_action_pressed("interact"):
		# 選項 focus 時 interact 交給 Button.pressed（預設 ui_accept 行為），
		# 這裡只處理「無選項／打字機」情形
		if _has_focused_choice():
			return
		_advance()
		get_viewport().set_input_as_handled()
		return
	if event is InputEventMouseButton and event.pressed \
			and event.button_index == MOUSE_BUTTON_LEFT:
		# 點空白（非選項按鈕區）＝繼續/快進。按鈕點擊由 Button 自己吃掉，
		# 不會冒泡到這裡（mouse_filter=STOP）
		_advance()
		get_viewport().set_input_as_handled()


func _focused_index() -> int:
	var i := -1
	var found := -1
	for k in _choices_box.get_children():
		if k is Button:
			if (k as Button).has_focus():
				found = i
			i += 1
	return found if found >= 0 else 0


func _has_focused_choice() -> bool:
	for k in _choices_box.get_children():
		if k is Button and (k as Button).has_focus():
			return true
	return false
