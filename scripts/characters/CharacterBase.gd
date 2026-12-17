class_name CharacterBase
extends CharacterBody3D
## 角色基類：血量/魔力/動畫/受擊。動畫直接用 glb 內建 AnimationPlayer，
## 狀態機（StateMachine 子節點）驅動播放哪一段。

signal hp_changed(hp: float, max_hp: float)
signal mana_changed(mana: float, max_mana: float)
signal died
signal anim_finished

@export var stats: CharacterStats:
	set(v):
		stats = v
		if stats != null:
			max_mana = stats.max_mana
@export var faction: StringName = &"monster"

var hp := 100.0
## iter-39 防禦（減傷比例 0~0.7）：受擊者欄位，玩家由 InventorySystem
## 裝備加成單點套上（apply_gear_bonuses）；怪物無裝備來源恆 0。
var defense := 0.0
## 最後受擊時刻（真實 ms，take_damage 單點記帳）。0＝從未受擊。
var last_damage_msec := 0
var mana := 50.0
var max_mana := 0.0
var gravity := 18.0

## 狀態名 -> 模型動畫片段（場景可覆寫）
@export var anim_map: Dictionary = {
	&"Idle": &"Idle",
	&"Move": &"Walking_A",
	&"Run": &"Running_A",
	&"Attack": &"1H_Melee_Attack_Slice_Diagonal",
	&"Cast": &"Spellcast_Shoot",
	&"Hit": &"Hit_A",
	&"Die": &"Death_A",
	&"Dodge": &"Dodge_Forward",
}

var anim: AnimationPlayer = null
var model_root: Node3D = null
var hurtbox: Hurtbox = null
var machine: StateMachine = null
## 狀態名 -> 片段的臨時覆蓋（MonsterAI.play_state_named 用）
var anim_override: Dictionary = {}
## 標記為 BOSS（場景設定；群組只能進樹前加，anim_override 在 _ready 時還是空，
## 所以 boss 群組歸屬要靠這個 export，不能靠 anim_override）
@export var is_boss := false


func _ready() -> void:
	if stats != null:
		hp = stats.max_hp
		mana = stats.max_mana
	gravity = Constants.GRAVITY
	machine = get_node_or_null("StateMachine")
	model_root = get_node_or_null("ModelRoot")
	hurtbox = get_node_or_null("Hurtbox")
	if model_root != null:
		for c in model_root.get_children():
			if c is AnimationPlayer:
				anim = c
				break
	if anim != null:
		anim.animation_finished.connect(_on_anim_finished)
	if hurtbox != null:
		var grp := "hurtbox_player" if faction == CombatSystem.FACTION_PLAYER else "hurtbox_monster"
		hurtbox.add_to_group(grp)
		hurtbox.owner_char = self
		hurtbox.damaged.connect(_on_damaged)
	if machine != null:
		machine.setup(self)
	add_to_group("character")
	# 群組以 faction 為準。注意 Godot 4.8 bug：remove_from_group(name) 對
	# @export StringName 屬性值等於 name 的節點，會把該群組歸屬「改名」而非移除
	# （實測：怪物 remove_from_group(&"monster") 反而被加進 "player"）。
	# 因此採「只加不減」：每個角色只 add 自己 faction 的群組，
	# 且 faction 一律在進樹前設好（.tscn 或生成時），_ready 之後不再改。
	if faction == CombatSystem.FACTION_MONSTER:
		# ★ 分批出場的佇列怪（iter-21）不算「敵人在場」：CharacterBase
		# 在字面量 Main.tscn 下 owner==null，owner 判據不可靠，改沿父鏈
		# 找 WaveQueue 容器（有名字＝我們建的容器，不靠節點深度）。
		# 否則玩家站在原地被佇列怪的 hurtbox 隔空觸發受擊（實測踩坑）
		var queued := false
		var pa := get_parent()
		while pa != null:
			if String(pa.name) == "WaveQueue" or bool(pa.get_meta("wave_queue", false)):
				queued = true
				break
			pa = pa.get_parent()
		if not queued:
			add_to_group("hostile_monster")
		if is_boss:
			add_to_group("boss_warlord")
	else:
		add_to_group("friendly_" + String(faction))
	_enter_hook()


## 子類在狀態機 setup 前的额外初始化（camera、訊號等）
func _enter_hook() -> void:
	pass



func _physics_process(delta: float) -> void:
	# 探針局（process_mode=DISABLED）不推進物理：父級 move_and_slide 在
	# velocity 殘留時仍會位移——iter-27 DBG 實測「凍結怪」以 ~0.02m/幀
	# 爬回玩家（進樹前的位移/AI 殘留速度）。探針把位置釘死後，本函式
	# 一動它就把釘好的距離吃掉，冷卻相位全亂。DISABLED 節點本來就不該
	# 有任何 physics 行為，這裡直接停擺（遊戲內不會有 DISABLED 的怪）
	if process_mode == Node.PROCESS_MODE_DISABLED:
		return
	if not is_on_floor():
		velocity.y -= gravity * delta
	else:
		velocity.y = 0.0
	if machine != null:
		machine.update(delta)
	# Die 狀態（含結算/重生等待）不推進物理：MonsterAI._physics_process 每幀按
	# AI 決策重設 velocity，state 裡歸零一次壓不住（實測死亡後仍滑步）。
	# 用字串比對：--script 模式下 class_name State 不在全域命名空間。
	if machine != null and machine.current != null \
			and StringName(String(machine.current.name)) == &"Die":
		velocity = Vector3.ZERO
		if is_node_ready():
			# 推進物理讓屍體落地/停住，但速度恆為零（Die 就是不再移動）。
			# is_node_ready 防呆：_ready 前 _physics_process 可能先跑。
			move_and_slide()
		return
	move_and_slide()


func face_direction(dir: Vector3, delta: float, speed_mult := 10.0) -> void:
	dir = Vector3(dir.x, 0, dir.z)
	if dir.length_squared() < 0.001:
		return
	var target := atan2(dir.x, dir.z)
	rotation.y = lerp_angle(rotation.y, target, minf(1.0, speed_mult * delta))


## 播一段狀態動畫。loop=true 循環（Idle/Move），false 播一次（Attack/Hit/Die）
func play_state(state_name: StringName, loop := false) -> void:
	if anim == null:
		return
	var clip: StringName = anim_override.get(state_name, &"")
	if clip == &"":
		clip = anim_map.get(state_name, &"")
	if clip == &"" or not anim.has_animation(clip):
		return
	if loop:
		anim.play(clip, -0.1, Animation.LOOP_LINEAR)
	else:
		anim.play(clip, -0.1, Animation.LOOP_NONE)


func _on_anim_finished(_name: String) -> void:
	anim_finished.emit()
	# 通知狀態機：非循環動畫播完（State.on_anim_finished 自選要不要理會）。
	# 用字串呼叫：--script（headless test）模式下 class_name State 不在
	# 全域命名空間，`is State` 會解析失敗（既有測試同惯例）。
	if machine != null and machine.current != null \
			and machine.current.has_method("on_anim_finished"):
		machine.current.call("on_anim_finished")


func _max_hp() -> float:
	return stats.max_hp if stats else hp


func _max_mana() -> float:
	return max_mana if max_mana > 0.0 else mana


func take_damage(amount: float, from_node: Node3D) -> void:
	if hp <= 0.0:
		return
	# 受擊記帳（真實 ms）：玩家脫戰回血的「還在戰鬥」判据之一（圈內無敵
	# ≠ 不在挨打——遠端法師在 5m 圈外放風弾）。單點記錄，所有扣血都
	# 經過本函式。
	last_damage_msec = Time.get_ticks_msec()
	# iter-39 防禦減傷：defense 是「受擊者」欄位（玩家由裝備單點套上，
	# 怪物無來源恆 0）。減傷在記帳之後、扣血之前——受擊時間戳是事實，
	# 減傷是結果。減傷後的實傷進飄字，玩家看到的是帳面真實數字。
	var final_amount := amount * (1.0 - clampf(defense, 0.0, 0.7))
	var lethal := hp - final_amount <= 0.0
	hp = maxf(0.0, hp - final_amount)
	hp_changed.emit(hp, _max_hp())
	# 傷害飄字（FloatingTexts autoload）：受擊者頭頂浮字。from_player＝
	# 攻擊者是玩家（決定配色：打怪暖白／玩家挨打刺紅）。字掛 CanvasLayer
	# 不掛本節點——屍體 2 秒移除不能帶走反饋字。用字串取 autoload：
	# --script 測試模式 class_name/autoload 不在全域命名空間（iter-25 雷）。
	var ft := get_node_or_null("/root/FloatingTexts")
	if ft != null:
		ft.call("popup", self, final_amount,
			is_instance_valid(from_node) and bool(from_node.is_in_group("player")),
			lethal)
	# 受擊頓幀（HitStop autoload）。只給「玩家砍中怪」與「致命一擊」：
	#  · 玩家受擊不頓——被圍毆時連續頓幀會把操作手感打成暈眩感
	#  · 致命一擊不分方向都頓——補刀瞬間的頓感是擊殺回饋的一半
	# 用字串呼叫：--script 測試模式下 autoload 不在全域命名空間
	var hs := get_node_or_null("/root/HitStop")
	if hs != null and (lethal or faction == CombatSystem.FACTION_MONSTER):
		hs.call("bump", lethal)
	if machine == null:
		return
	if hp <= 0.0:
		machine.transition(&"Die", from_node)
	else:
		machine.transition(&"Hit", from_node)


func _on_damaged(amount: float, from_node: Node3D) -> void:
	take_damage(amount, from_node)


func restore_vitals(new_hp: float, new_mana: float) -> void:
	hp = clampf(new_hp, 1.0, _max_hp())
	mana = clampf(new_mana, 0.0, _max_mana())
	hp_changed.emit(hp, _max_hp())
	mana_changed.emit(mana, _max_mana())


func spend_mana(cost: float) -> bool:
	if mana < cost:
		return false
	mana -= cost
	mana_changed.emit(mana, _max_mana())
	return true


func regen_mana(amount: float, delta: float) -> void:
	if mana >= _max_mana():
		return
	mana = minf(_max_mana(), mana + amount * delta)
	mana_changed.emit(mana, _max_mana())
