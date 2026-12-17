extends Node
## 傷害飄字（iter-26）：受擊瞬間在目標頭頂浮出數字，上飘＋淡出後自毀。
##
## 設計取捨：
##  · 世界座標→螢幕：每幀 Camera3D.unproject_position 重投影，飄字「釘」在
##    受擊者頭頂跟著走（角色移動/鏡頭跟隨都不脫錨）。本專案是俯視斜角
##    跟隨鏡頭，受擊者幾乎恆在鏡頭前；鏡頭外/背後點 unproject 的鏡像假位
##    會因 0.9s 生命＋淡出自我掩蓋，不另做視深過濾（實測無感，過濾反而
##    把側後方合法字夾到畫面邊緣亂跳）。
##  · 節點用 Label 挂自建 CanvasLayer(layer=10, HUD 之上)。process_mode=
##    ALWAYS：結算暫停時在飛的字照樣走完；受擊頓幀（time_scale 壓低）時
##    delta 跟著慢＝「子彈時間看清傷害數字」，這是正確手感不是 bug。
##  · 同目標連續受擊往上疊字（STACK_PX），避免數字互相蓋字糊成一團。
##  · 數值全部由呼叫端給（take_damage 的 amount／lethal），本節點零魔法
##    數值來源於遊戲平衡——這裡的常數全是「演出參數」，屬 fx 自己管轄。
##
## autoload：FloatingTexts = scripts/fx/FloatingTexts.gd（纯程式碼可 autoload）。

const RISE_PX := 46.0          # 總上飘距離（螢幕像素）
const LIFETIME := 0.9          # 秒：上飘＋淡出全程
const FADE_FRAC := 0.45        # 生命尾段這個比例用來淡出
const STACK_PX := 22.0         # 同目標連續受擊的字間垂直間距
const HEAD_Y := 1.6            # 錨點＝目標原點上方的「頭頂」高度（公尺）
const MAX_ACTIVE := 40         # 硬上限：群毆刷屏時丟最老的（防 UI 節點爆量）
const FONT_SIZE := 30
const COLOR_PLAYER_HIT := Color(1.0, 0.36, 0.3, 1)   # 玩家受擊＝刺紅（警告）
const COLOR_MONSTER_HIT := Color(1.0, 0.9, 0.55, 1)  # 打到怪＝暖白（回饋）
const COLOR_CRITICAL := Color(1.0, 0.62, 0.12, 1)    # 致命一擊＝橙（高潮）
const COLOR_HEAL := Color(0.45, 1.0, 0.5, 1)         # 治療＝綠（回復）
const CRITICAL_SIZE_MULT := 1.35   # 致命一擊字放大（高潮感，演出參數非平衡值）

var _layer: CanvasLayer = null
var _font: Font = null
var _items: Array[Dictionary] = []  # {label, anchor: int(-id), age, stack, pos}
var _stacks := {}                   # 目標 instance_id → 目前堆疊高度(px)


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_layer = CanvasLayer.new()
	_layer.layer = 10  # HUD 之上：飄字壓血條沒關係，數字被擋才是問題
	add_child(_layer)
	_font = load("res://assets/fonts/NotoSansTC.ttf")


## 在目標頭頂浮出傷害字。from_player 決定配色方向、lethal 升橙（暴擊感）。
func popup(target: Node3D, amount: float, from_player: bool, lethal: bool) -> void:
	if _layer == null or not is_instance_valid(target):
		return
	if _items.size() >= MAX_ACTIVE:
		_kill_at(0)
	var col := COLOR_MONSTER_HIT if from_player else COLOR_PLAYER_HIT
	var mult := 1.0
	if lethal:
		col = COLOR_CRITICAL
		mult = CRITICAL_SIZE_MULT
	_add_text(target, str(int(round(amount))), col, mult, target.get_instance_id())


## 治療飄字（iter-27）：綠字＋前綴「＋」，與傷害共用軌道（釘錨／上飘／
## 淡出／疊字全同一套）。走獨立入口而非硬擠 popup：治療不是負傷害，
## 語意、配色、文字都不同，硬共用參數組合會把 lethal/from_player 搞混。
func popup_heal(target: Node3D, amount: float) -> void:
	if _layer == null or not is_instance_valid(target):
		return
	if _items.size() >= MAX_ACTIVE:
		_kill_at(0)
	_add_text(target, "＋%d" % int(round(amount)), COLOR_HEAL, 1.0, target.get_instance_id())


## 護盾吸收飄字（iter-41 盾牆）：金字＋前綴「盾」，與治療同軌道。
const COLOR_SHIELD := Color(1.0, 0.82, 0.35, 1)  # 護盾吸收＝金（守護）


func popup_shield(target: Node3D, amount: float) -> void:
	if _layer == null or not is_instance_valid(target):
		return
	if _items.size() >= MAX_ACTIVE:
		_kill_at(0)
	_add_text(target, "盾 %d" % int(round(amount)), COLOR_SHIELD, 1.0, target.get_instance_id())


## 通用文字飄字（iter-39 掉落「获得：青銅短劍」）：治療綠、尺寸 1.0，
## 與傷害/治療共用軌道。走入口不直達 _add_text：外部不碰內部配色表。
func popup_label(target: Node3D, text: String) -> void:
	if _layer == null or not is_instance_valid(target) or text == "":
		return
	if _items.size() >= MAX_ACTIVE:
		_kill_at(0)
	_add_text(target, text, COLOR_HEAL, 1.0, target.get_instance_id())


func _add_text(target: Node3D, text: String, col: Color, size_mult: float,
		anchor_id: int) -> void:
	var label := Label.new()
	label.text = text
	label.add_theme_font_override("font", _font)
	label.add_theme_font_size_override("font_size", int(round(FONT_SIZE * size_mult)))
	label.add_theme_color_override("font_color", col)
	label.add_theme_color_override("font_outline_color", Color(0.05, 0.03, 0.02, 0.9))
	label.add_theme_constant_override("outline_size", 6)
	label.reset_size()
	_layer.add_child(label)
	var stack := float(_stacks.get(target.get_instance_id(), 0.0))
	_stacks[target.get_instance_id()] = stack + STACK_PX
	# ★ anchor 存 instance-id（int）而非物件引用：Dictionary 裡放已 free
	#   的物件時，Godot 對該字典任何寫入（it["age"]=…）都拋
	#   "assign invalid previously freed instance"（--script 局實測刷屏）
	_items.append({
		"label": label, "anchor": anchor_id, "age": 0.0, "stack": stack,
	})


func _process(delta: float) -> void:
	if _items.is_empty():
		if not _stacks.is_empty():
			_stacks.clear()  # 場上無飄字＝一轮受擊結束，清堆疊鍵
		return
	var i := _items.size()
	while i > 0:
		i -= 1
		var it: Dictionary = _items[i]
		# anchor 是 instance-id（int，永不 dangling）；節點死了回 null
		var anchor := instance_from_id(int(it["anchor"])) as Node3D
		var label: Label = it["label"]
		if anchor == null or not is_instance_valid(anchor) \
				or label == null or not is_instance_valid(label):
			_kill_at(i)  # 受擊者已移除：字跟著消失，不飄幽靈數字
			continue
		var age := float(it["age"]) + delta
		if age >= LIFETIME:
			_kill_at(i)
			continue
		it["age"] = age
		var scr := _screen_of(anchor.global_position + Vector3(0.0, HEAD_Y, 0.0))
		var t := age / LIFETIME
		# 釘錨點＋上飘（t² 越衝越快）＋同目標堆疊
		var pos := scr - Vector2(0.0, RISE_PX * t * t + float(it["stack"]))
		label.position = pos
		label.modulate.a = 1.0 if t < (1.0 - FADE_FRAC) \
			else clampf((1.0 - t) / FADE_FRAC, 0.0, 1.0)


func _screen_of(world_pos: Vector3) -> Vector2:
	var vp := get_viewport()
	var cam: Camera3D = vp.get_camera_3d() if vp != null else null
	if cam == null:
		return Vector2(640.0, 360.0)  # 無鏡頭（極端早期）：屏幕中央兜底
	return cam.unproject_position(world_pos)


func _kill_at(i: int) -> void:
	if i < 0 or i >= _items.size():
		return
	var it: Dictionary = _items[i]
	_items.remove_at(i)
	var label: Label = it["label"]
	if label != null and is_instance_valid(label):
		label.queue_free()
