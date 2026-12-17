class_name PlayerController
extends CharacterBase
## 第三人稱主角：WASD 相對相機移動、滑鼠轉向相機、三招式（斬擊/火球/閃避）

signal camera_yaw_changed(yaw: float)

@export var abilities: Array[AbilityData] = []

var input_dir := Vector3.ZERO
var cam_pivot: Node3D = null
var cam_pitch := 0.35
var mouse_sensitivity := Constants.MOUSE_SENSITIVITY_DEFAULT
var cooldowns := {}
var pending_ability: AbilityData = null
var move_speed_scale := 1.0

## 魔力再生改讀資料驅動 resources/characters/Player.tres（iter-25 平衡巡視：
## 原 @onready 硬編 4.0 散落代碼，resources 是數值唯一來源）
var mana_regen: float = 0.0

# --- 脫戰回血（iter-27）---
# 平衡值走 resources 慣例（CharacterStats.hp_regen，Player.tres=2.0，
# 與 mana_regen 同規——代碼只留兜底預設，散落即平衡失真）
@export_range(0.0, 100.0) var hp_regen: float = 2.0
# 以下非數值平衡：觸發定義（偵測圈／冷卻）與飄字節流，鏡像在 heal_probe
const OUT_OF_COMBAT_MS := 4000        # 最後接敵後多久開始回
const ENEMY_DETECT_RADIUS := 5.0      # 偵測圈（公尺）
var _combat_since := -OUT_OF_COMBAT_MS  # 最後「圈內有敵」時刻（ms）
var _heal_accum := 0.0                  # 飄字節流累積（湊滿 1 點浮一字）

# iter-39：裝備加成（基準＝resources/characters/Player.tres 原始值，
# _enter_hook 從 .tres 重取一次；之後全部「基準+加成」覆寫，冪等）
var _inventory: Node = null
var _gear_base_ready := false
var _base_attack_mult := 1.0
var _base_mana_regen := 0.0
var _base_hp_regen := 0.0
var _base_max_mana := 0.0
var _base_max_hp := 0.0


func _enter_hook() -> void:
	# faction 必須在進樹前（.tscn）就設為 player，這裡不再改（Godot 4.8 的
	# 群組/屬性互動 bug：運行動詞改 @export StringName 會扭曲群組歸屬）。
	# 只加不減：從怪物場景實例化出來的殘留 "monster" 標記在此忽略，
	# 所有判定一律用 friendly_player / hostile_monster 群組。
	add_to_group("player")
	add_to_group("friendly_player")
	mouse_sensitivity = float(ConfigStore.get_value(
		"mouse_sensitivity", Constants.MOUSE_SENSITIVITY_DEFAULT))
	for ab in abilities:
		cooldowns[ab.id] = 0.0
	mana_regen = stats.mana_regen if stats != null else 0.0
	hp_regen = stats.hp_regen if stats != null and stats.hp_regen > 0.0 else hp_regen
	# iter-39：記裝備前的基準（★ 只記一次、且在套裝之前）。
	# 基準來源＝stats 現值，但必須守兩個門：
	#  1. _gear_base_ready＝本「實例」沒記過（換區重進的新實例要重記，
	#     否則沿用舊實例基準會錯——踩坑：跨實例共用旗標致卸裝不回基準）
	#  2. 本進程還沒套過裝（InventorySystem.equipment_hook_count()==0）：
	#     此時 stats 現值必為乾淨值。讀檔局的存量裝備要等本 hook 之後
	#     的 apply_to 才寫進 stats（順序：記基準 → apply_to），天然安全。
	# 為什麼不從 .tres 重取：load() 回全域快取同一實例（髒）、文字 parse
	# 在匯出 remap 環境不可靠——兩條路都踩過坑，現值＋守門是唯一穩的。
	if not _gear_base_ready and stats != null:
		var inv0 := get_node_or_null("/root/InventorySystem")
		var clean := inv0 == null or int(inv0.call("equipment_hook_count")) == 0
		if clean:
			_gear_base_ready = true
			_base_attack_mult = stats.attack_damage_mult
			_base_mana_regen = float(stats.mana_regen)
			_base_hp_regen = float(stats.hp_regen)
			_base_max_mana = float(stats.max_mana)
			_base_max_hp = float(stats.max_hp)
	GameManager.player_hp_changed.emit(hp, _max_hp())
	GameManager.player_mana_changed.emit(mana, _max_mana())
	hp_changed.connect(func(h, m): GameManager.player_hp_changed.emit(h, m))
	mana_changed.connect(func(v, m): GameManager.player_mana_changed.emit(v, m))
	died.connect(func(): GameManager.on_player_died())
	# iter-39：裝備加成接入點（autoload 經樹取，--script 測試局照樣可用）。
	# 只接一次：換區重進時新玩家實例接新線，舊實例連同連線一併 free
	_inventory = get_node_or_null("/root/InventorySystem")
	if _inventory != null:
		if not _inventory.is_connected(
				"equipment_changed", Callable(self, "_on_equipment_changed")):
			_inventory.call("apply_to", self)
			_inventory.connect(
				"equipment_changed", Callable(self, "_on_equipment_changed"))


## iter-39：裝備變更 → 重新套用全部加成。
## 上限類一律走「還原基準 + 加成」的算術覆寫（非累加），重複呼叫冪等。
func _on_equipment_changed(_slot: StringName, _item: Resource) -> void:
	if _inventory != null:
		_inventory.call("apply_to", self)


## iter-39：InventorySystem 加成套用點（基準值 + 裝備加值，全部覆寫式、冪等）。
## 由 InventorySystem.apply_to 呼叫——強度來源只在背包一處。
func apply_gear_bonuses(bonus: Dictionary) -> void:
	if stats != null:
		stats.attack_damage_mult = _base_attack_mult \
			+ float(bonus.get("attack_mult_add", 0.0))
	# HP 上限：一律從基準覆寫。提高先補差值、降低先鉗現值，血條即時對。
	if stats != null and _base_max_hp > 0.0:
		var new_max_hp := _base_max_hp + float(bonus.get("max_hp_add", 0.0))
		var prev := float(stats.max_hp)
		if not is_equal_approx(new_max_hp, prev):
			stats.max_hp = new_max_hp
			if new_max_hp > prev:
				hp += new_max_hp - prev
			else:
				hp = minf(hp, new_max_hp)
			hp_changed.emit(hp, _max_hp())
	var mr: float = _base_mana_regen + float(bonus.get("mana_regen_add", 0.0))
	# 回魔下限 0.1：完全封死回魔會讓火球打完無法再回（經濟測試紅線）
	mana_regen = maxf(0.1, mr)
	# 魔力上限同 HP：從基準覆寫，不讀可能被上一局污染的 max_mana
	if _base_max_mana > 0.0:
		var new_max_mana := _base_max_mana + float(bonus.get("max_mana_add", 0.0))
		if new_max_mana > max_mana:
			# 藍上限提高：現值按比例抬升，不讓「裝完藍變少」
			var ratio := 1.0
			if max_mana > 0.0:
				ratio = clampf(mana / max_mana, 0.0, 1.0)
			max_mana = new_max_mana
			mana = minf(max_mana, maxf(mana, ratio * max_mana))
		elif new_max_mana < max_mana:
			# 藍上限降低（卸藍裝）：先壓 max 再鉗 mana
			max_mana = new_max_mana
			mana = minf(mana, max_mana)
	# 防禦：CharacterBase 無 stats 的怪不受影響（defense 預設 0）
	defense = clampf(float(bonus.get("defense_add", 0.0)), 0.0, 0.7)


func _unhandled_input(event: InputEvent) -> void:
	if GameManager.state != GameManager.AppState.PLAYING:
		return
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		if cam_pivot != null:
			cam_pivot.rotation.y -= event.relative.x * mouse_sensitivity
			rotation.y = cam_pivot.rotation.y
			camera_yaw_changed.emit(cam_pivot.rotation.y)
			cam_pivot.rotation.x = clampf(
				cam_pivot.rotation.x + event.relative.y * mouse_sensitivity,
				Constants.CAMERA_PITCH_MIN, Constants.CAMERA_PITCH_MAX)
		return
	if machine == null or machine.current == null:
		return
	var st: StringName = machine.current.name
	if st == &"Die" or st == &"Hit":
		return
	if event.is_action_pressed("attack"):
		try_cast(abilities[0])
	elif event.is_action_pressed("cast"):
		if abilities.size() > 1:
			try_cast(abilities[1])
	elif event.is_action_pressed("dodge"):
		# 走統一入口：有冷卻/魔力檢查（Dodge.tres 資料驅動），冷卻中不放無敵滾
		if abilities.size() > 2:
			try_cast(abilities[2])
		else:
			machine.transition(&"Dodge")


func _physics_process(delta: float) -> void:
	# 收集輸入方向（相機相對）
	input_dir = Vector3.ZERO
	input_dir.x = Input.get_axis("move_left", "move_right")
	input_dir.z = Input.get_axis("move_back", "move_forward")
	if input_dir.length_squared() > 1.0:
		input_dir = input_dir.normalized()
	if cam_pivot != null:
		input_dir = input_dir.rotated(Vector3.UP, cam_pivot.rotation.y)
	for k in cooldowns.keys():
		cooldowns[k] = maxf(0.0, cooldowns[k] - delta)
	# 全局回魔唯一入口＝本行（數值讀 Player.tres.mana_regen）。
	# PlayerMoveState 另有「站著回得快」的加成（該狀態在場時疊加），
	# 其他狀態（Attack/Cast/Hit/Die/Dodge）不再各自回魔——
	# iter-25 平衡巡視收斂：回魔散落多處會把總回魔藏進狀態疊加裡
	regen_mana(mana_regen, delta)
	# 脫戰回血（iter-27）：離開戰鬥 4 秒後緩回，滿血或戰鬥中零回。
	# 與回魔同規——全局唯一入口＝本行，散落即平衡失真。
	# 設計意圖：玩家被咬幾口後「拉離戰鬥等回血」是走位獎勵，但速率
	# 低到不能取代謹慎（10% 血要等 4s＋5s），BOSS 追著咬幾乎不回。
	#
	# 戰鬥偵測＝物理距離圈 _any_enemy_near（5m）。本專案無仇恨系統，
	# 「攻擊最後時刻」這種代理打空刀就回血、又難驗。
	# 冷卻錨點＝「最後中斷時刻」（接敵/受擊/未就位都把錨點推到當下）：
	# 分批出場（iter-21 佇列）下佇列怪遲早進圈，若錨點停在最後受擊時刻，
	# 每批怪進場前都能白嫖一段完整回復。真正連續脫戰 4s 才開始回。
	#
	# ★ 載入完成閘 _load_settled（iter-27 用 save_test 連抓三條誤回）：
	#   正常局與讀檔局的 state=PLAYING 都設在 Main._ready 同步段，但
	#   怪物生成/存檔 hp 都在協程深處晚 30+ 幀——其間「圈內無敵」＋
	#   「hp 低於 max」同時成立，回血閘門把場景預設值回充、讀檔 hp
	#   被覆寫前先頂高。解法：未就位時把 _combat_since 逐幀推到當下
	#   （等同「一直在戰鬥」），就位後冷卻自然從就位時刻重新起算。
	# ★ hp 寫入者盤點（本閘只護玩家，玩家 hp 全部寫入點）：
	#   restore_vitals（Main 協程讀檔／測試）、take_damage（正常路徑）、
	#   本檔治療。ScreenshotMode --dodge-shot 直寫 hp 是截圖工具，非遊戲
	#   路徑。SpawnSystem 在 Main 直下無名字→不進群組，就位訊號用
	#   場景兄弟節點直接取（--script 手掛 Main 也適用； autoload 雷不同）。
	# ★ 不能用 hp_changed 做受擊偵測：本檔治療支線自己也 emit，
	#   同一訊號不能又當治療輸出又當受擊輸入。
	var healed := 0.0

	if GameManager.state == GameManager.AppState.PLAYING \
			and hp_regen > 0.0 \
			and hp < _max_hp():
		# 受擊也算接敵：怪追丟出圈、但玩家還在挨投射物的場景，
		# 「圈內無敵」≠「不在戰鬥」（iter-27 heal_probe 相位 3 實測：
		# 法師遠端放風弾，玩家被咬血卻因圈內無敵被判定脫戰回血）。
		# 訊號源用 last_damage_msec（take_damage 單點記帳），不碰
		# hp_changed（本檔治療支線自己也 emit，會自我污染）。
		# ★ 用 > 而非 >=：headless 空轉一物理幀真實 ~8ms，冷卻尾拍的
		# 取樣抖動會被 >= 吞掉整整一拍（heal_probe 首拍 0.033/0.067
		# 實測：4000ms 整點幀不存在）。放 8ms 容差對實機 16ms 幀無感。
		if _any_enemy_near() or not _spawn_settled() \
				or Time.get_ticks_msec() - last_damage_msec < OUT_OF_COMBAT_MS:
			_combat_since = Time.get_ticks_msec()
			_heal_accum = 0.0
			# 受擊同幀清掉冷卻錨點（_combat_since 是「上次中斷」的另一半
			# 記憶）：只靠 dmg_gap 撐 4s 的話，玩家受擊後跑開、4s 後
			# dmg_gap 退出而錨點停在受擊前＝白嫖一段完整回血
		elif Time.get_ticks_msec() - _combat_since > OUT_OF_COMBAT_MS:
			# 連續回血（iter-27 heal_probe 連踩六次收斂）：冷卻屆滿後
			# 每物理幀回 delta×速率（血條連續滴），錨點不順延——
			# 中斷（接敵/受擊/未就位）由上面分支把錨點推到當下＝
			# 冷卻整個重數，佇列怪遲早進圈也白嫖不到一段完整回復。
			# ★ 量測口徑（寫死避免下輪重踩）：冷卻用真實 ms
			# （ticks_msec）、每拍量用 delta。headless 物理 ~125Hz、
			# delta 恆 1/60 → 每秒回量＝速率×60/物理Hz（實機 60Hz
			# 恰為名義值 2/s）。條件用 > 不用 >=：headless 空轉一
			# 物理幀真實 ~8ms，4000ms 整點幀不存在，>= 的邊界幀會被
			# 取樣抖動吞掉（heal_probe 首拍 0.033 實測）。
			# 「逐拍順延錨點」舊設計已否決：一拍 0.033 × 每拍重置
			# 4s 計時器＝10 真實秒共回 0.03，回血形同凍結。
			healed = minf(hp_regen * delta, _max_hp() - hp)
			hp += healed
	# 訊號只在「真的回了血」這一幀發（受擊扣血由 take_damage 自己發）。
	# 每幀 emit 會讓下游收到重複訊號（iter-27 踩過：回血中間值被推進
	# 存檔鏈，save_test 讀檔 55 → 57.97）
	if healed > 0.0:
		hp_changed.emit(hp, _max_hp())
		# 飄字節流：每回滿 1 點才浮一個綠字（delta 級的小數回復
		# 逐幀浮字＝刷屏災難，iter-26 的 MAX_ACTIVE 是兜底不是方案）
		_heal_accum += healed
		if _heal_accum >= 1.0:
			var ft := get_node_or_null("/root/FloatingTexts")
			if ft != null:
				ft.call("popup_heal", self, _heal_accum)
			_heal_accum -= floorf(_heal_accum)
	super(delta)


## 敵人在偵測圈內＝在戰鬥（與 MonsterAI 的追擊距離同量級，5m）。
## 用 group 掃描而非 signal：怪由 SpawnSystem 動態生成，接線成本高
## 且要處理死亡移除；5m 圈每物理幀掃一次，量級與 AI 自己的掃描相同。
func _any_enemy_near() -> bool:
	# ★ 掃 hostile_monster 而非 character（iter-27 heal_probe 3b 抓到）：
	# faction 欄位對佇列怪失真——CharacterBase._ready 明知它在 WaveQueue
	# 容器裡（queued）而不給進 hostile_monster，faction 卻仍是 monster。
	# 掃 faction 會把「還沒出場、根本打不到玩家」的佇列怪也算成接敵，
	# 冷卻被一路壓住（3b 實測 cd 恆 0）。hostile_monster 才是「在場敵意」
	# 的单一真相：CharacterBase 只加不減＋SpawnSystem 入場補加，
	# queue_free 自動離群。hurtbox 受擊判定也是走這個群組（CombatSystem）。
	for n in get_tree().get_nodes_in_group("hostile_monster"):
		if n == self or not (n is Node3D):
			continue
		if float(n.get("hp")) > 0.0 \
				and global_position.distance_to((n as Node3D).global_position) <= ENEMY_DETECT_RADIUS:
			return true
	return false


## 本局生成是否就位（回血的載入期閘）。SpawnSystem 在 Main 直下、tscn
## 有名字，兄弟節點直接取；取不到（極端早期/場景結構外）一律回 false＝
## 保守當「未就位」，回血遲一點沒關係，誤回血是平衡事故。
## 注意 _load_settled 正常局（iter-27 起 spawn_all 尾端點火）與讀檔回填
## 局（_backfill_totals 點火）兩條路徑都覆蓋。
func _spawn_settled() -> bool:
	var ss := get_parent().get_node_or_null("SpawnSystem") if get_parent() != null else null
	if ss == null:
		return false
	return bool(ss.call("is_settled"))


func can_use(ab: AbilityData) -> bool:
	return cooldowns.get(ab.id, 0.0) <= 0.0 and mana >= ab.mana_cost


func try_cast(ab: AbilityData) -> bool:
	if not can_use(ab):
		return false
	if ab.attack_type == &"dodge":
		# 閃避不進攻擊/施法狀態：扣藍進冷卻後直接走狀態機 Dodge
		if not spend_mana(ab.mana_cost):
			return false
		cooldowns[ab.id] = ab.cooldown
		machine.transition(&"Dodge")
		return true
	if not spend_mana(ab.mana_cost):
		return false
	cooldowns[ab.id] = ab.cooldown
	pending_ability = ab
	machine.transition(&"Cast" if ab.attack_type == &"projectile" else &"Attack")
	return true
