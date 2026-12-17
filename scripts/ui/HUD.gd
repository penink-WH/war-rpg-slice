extends Control
## HUD：HP/魔力條、招式冷卻、任務進度、勝負結算面板。純 Control 繪製 + Noto 字體，無 emoji。

@onready var hp_bar: ProgressBar = %HpBar
@onready var mp_bar: ProgressBar = %MpBar
@onready var quest_label: Label = %QuestLabel
@onready var region_label: Label = %RegionLabel
@onready var wave_hint_label: Label = %WaveHintLabel
@onready var slash_cd: Label = %SlashCd
@onready var fire_cd: Label = %FireCd
@onready var dodge_cd: Label = %DodgeCd
@onready var dash_cd: Label = %DashCd
@onready var nova_cd: Label = %NovaCd
@onready var chain_cd: Label = %ChainCd
@onready var shield_cd: Label = %ShieldCd
@onready var heal_cd: Label = %HealCd
@onready var result_panel: Panel = %ResultPanel
@onready var result_label: Label = %ResultLabel
@onready var new_record_label: Label = %NewRecordLabel
@onready var countdown_label: Label = %CountdownLabel
@onready var boss_box: Control = %BossBox
@onready var boss_bar: ProgressBar = %BossBar
@onready var boss_label: Label = %BossLabel

var _player: PlayerController = null
var _boss: Node = null
var _boss_fill_normal: StyleBoxFlat = null
var _boss_fill_dying: StyleBoxFlat = null
var _boss_fill_enraged: StyleBoxFlat = null
var _boss_text_normal := Color(0.95, 0.82, 0.6, 1)
var _boss_text_enraged := Color(1.0, 0.45, 0.35, 1)
var _fonts: Font = null
var _best_key := ""


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_fonts = load("res://assets/fonts/NotoSansTC.ttf")
	_fonts = load("res://assets/fonts/NotoSansTC.ttf")
	apply_font()
	# BOSS 血條 fills 預製（正常橙紅／瀕死暗紅），每幀只做 override 切換
	_boss_fill_normal = StyleBoxFlat.new()
	_boss_fill_normal.bg_color = Color(0.72, 0.32, 0.08, 1)
	_boss_fill_dying = StyleBoxFlat.new()
	_boss_fill_dying.bg_color = Color(0.45, 0.08, 0.06, 1)
	# 狂暴血條：更亮的熾紅（與普通橙、瀕死暗紅三檔可分辨）
	_boss_fill_enraged = StyleBoxFlat.new()
	_boss_fill_enraged.bg_color = Color(0.88, 0.18, 0.05, 1)
	GameManager.player_hp_changed.connect(_on_hp)
	GameManager.player_mana_changed.connect(_on_mana)
	GameManager.monster_count_changed.connect(func(_a, _t): _update_quest())
	GameManager.item_collected.connect(func(_n, _c): _update_quest())
	GameManager.game_won.connect(func(): _show_result(true))
	GameManager.game_lost.connect(func(): _show_result(false))
	GameManager.defeat_timeout.connect(_on_defeat_timeout)
	result_panel.visible = false
	# Buttons 節點在 HUD.tscn 更新前可能被快取場景引用：防呆取得
	var rbtns := result_panel.get_node_or_null("Buttons")
	if rbtns != null:
		rbtns.get_node("RetryBtn").pressed.connect(_on_retry)
		rbtns.get_node("MenuBtn").pressed.connect(_on_menu)
	else:
		push_warning("HUD: ResultPanel/Buttons 缺失，結算按鈕未綁定")
	_update_quest()


func apply_font() -> void:
	if _fonts == null:
		return
	for n in find_children("*", "Label", true, false):
		(n as Label).add_theme_font_override("font", _fonts)
	for n in find_children("*", "Button", true, false):
		(n as Button).add_theme_font_override("font", _fonts)


## 結算倒數的真實秒計時：HUD 是 PROCESS_MODE_ALWAYS，結算瞬間若撞上
## 致命一擊的頓幀（Engine.time_scale 壓到 0.2），delta 跟着慢，
## 「N 秒後返回」會卡住不減（iter-19 實測）。用真實秒（ticks_usec）
## 計時，完全不受 time_scale／暫停影響；換場仍以 GameManager 的
## ALWAYS 倒數為準，這裡只是視覺鏡像。
var _countdown_last_usec := 0


func _process(_delta: float) -> void:
	# 任務列每幀刷新：分批出場（iter-21）後 monsters_alive 含佇列怪，
	# 「剩餘敵數」必須減掉尚未出場的，而放行那一刻沒有訊號——靠訊號
	# 驅動會讓 HUD 少算佇列怪、放行時又不更新，實測顯示「剩 7」
	_update_quest()
	_update_region_label()
	# 只加不換：已綁定的玩家有效就永遠不换（換場時新玩家可能比舊玩家
	# 早一幀進群組，「第一個」不是可靠依據）
	if _player == null or not is_instance_valid(_player):
		_player = null
		for c in get_tree().get_nodes_in_group("player"):
			if c is PlayerController:
				_player = c
				break
	if _player != null:
		slash_cd.text = _cd_text(_player, &"slash", "左键 斩击")
		fire_cd.text = _cd_text(_player, &"fireball", "E 火球")
		dodge_cd.text = _cd_text(_player, &"dodge", "空格 闪避")
		# iter-41：第 4–8 招冷卻列（数字键 2–6，對應 Player.tscn abilities 順序）
		if dash_cd != null:
			dash_cd.text = _cd_text(_player, &"dash_slash", "2 疾影斩")
		if nova_cd != null:
			nova_cd.text = _cd_text(_player, &"frost_nova", "3 冰霜新星")
		if chain_cd != null:
			chain_cd.text = _cd_text(_player, &"chain_lightning", "4 连锁闪电")
		if shield_cd != null:
			shield_cd.text = _cd_text(_player, &"shield_wall", "5 盾墙")
		if heal_cd != null:
			heal_cd.text = _cd_text(_player, &"field_heal", "6 圣光术")
		# iter-41：第 4–8 招式冷卻（鍵位 1–5，PlayerController._cast_index）
		dash_cd.text = _cd_text(_player, &"dash_slash", "1 疾影斩")
		nova_cd.text = _cd_text(_player, &"frost_nova", "2 冰霜新星")
		chain_cd.text = _cd_text(_player, &"chain_lightning", "3 连锁闪电")
		shield_cd.text = _cd_text(_player, &"shield_wall", "4 盾墙")
		heal_cd.text = _cd_text(_player, &"field_heal", "5 圣光术")
	_update_boss_bar()
	# 結算倒數提示（GameManager 結算倒數的視覺鏡像，換場以 GameManager 訊號為準）
	if _menu_countdown >= 0.0 and result_panel.visible:
		# 真實秒計時（見 _countdown_last_usec 註解）：致命一擊的頓幀
		# 會把 delta 壓到 0.2×，用 delta 遞減會讓倒數畫面卡住（iter-19）
		var now_usec := Time.get_ticks_usec()
		var real := float(now_usec - _countdown_last_usec) / 1_000_000.0
		_countdown_last_usec = now_usec
		# 防呆：換場/暫停造成的異常跳動（>1s）按 1 幀上限扣，避免瞬間歸零
		_menu_countdown -= minf(real, 1.0)
		countdown_label.text = "%d 秒後返回主選單" % int(ceilf(maxf(0.0, _menu_countdown)))


## 屏幕頂部 BOSS 血條：場上有亡靈將領才顯示，每幀跟血（低量轉暗紅）。
func _update_boss_bar() -> void:
	if _boss == null or not is_instance_valid(_boss):
		_boss = get_tree().get_first_node_in_group("boss_warlord")
	if _boss == null:
		boss_box.visible = false
		return
	var max_hp: float = float(_boss.get("stats").max_hp) if _boss.get("stats") != null else 220.0
	var hp: float = float(_boss.get("hp"))
	boss_box.visible = true
	boss_bar.max_value = max_hp
	boss_bar.value = clampf(hp, 0.0, max_hp)
	# 低於 30% 轉暗紅提示瀕死：用 theme 覆寫（取得共用 StyleBox 改色會污染其他條）
	boss_bar.add_theme_stylebox_override("fill",
		_boss_fill_dying if hp <= max_hp * 0.3 else _boss_fill_normal)
	# 狂暴提示：AI 狀態節點的 _enraged 旗標（duck 取：--script 模式 class_name 認不出。
	# 不能用 bool() 構造器——--script 模式下全域名解析不到，實測噴 nonexistent ctor）
	var st := _boss.get_node_or_null("StateMachine/Main")
	var enraged: bool = st != null and st.get("_enraged") == true
	boss_label.text = "亡靈將領——狂暴" if enraged else "亡靈將領"
	if enraged:
		# 狂暴血條轉熾紅＋標題每 0.5s 淡紅/金交替（真實秒，頓幀不歪——iter-20 雷）
		boss_bar.add_theme_stylebox_override("fill", _boss_fill_enraged)
		var blink := int(Time.get_ticks_msec() / 500) % 2 == 0
		boss_label.add_theme_color_override("font_color",
			_boss_text_enraged if blink else _boss_text_normal)
	else:
		boss_label.add_theme_color_override("font_color", _boss_text_normal)

func _cd_text(p: PlayerController, id: StringName, label_s: String) -> String:
	var cd: float = p.cooldowns.get(id, 0.0)
	if cd > 0.05:
		return "%s  %.1fs" % [label_s, cd]
	return label_s


func _on_hp(hp: float, max_hp: float) -> void:
	hp_bar.max_value = max_hp
	hp_bar.value = hp


func _on_mana(mp: float, max_mp: float) -> void:
	mp_bar.max_value = max_mp
	mp_bar.value = mp


func _update_quest() -> void:
	var relics_left := get_tree().get_nodes_in_group("relic").size()
	var relic_done := maxi(0, GameManager.RELICS_REQUIRED - relics_left)
	var boss_alive := not get_tree().get_nodes_in_group("boss_warlord").is_empty()
	# iter-21 分批出場：monsters_alive 含「還沒出場」的佇列怪，直接顯示會
	# 讓玩家以為全部敵人都已在場上。場外佇列數從 SpawnSystem._backlog 讀
	# （duck 取屬性：--script 模式 class_name 認不出）
	var field_left := GameManager.monsters_alive - _queued_enemies()
	var quest := "任務：擊敗骷髏（剩 %d）｜拾取聖物 %d/%d" % [
		maxi(0, field_left),
		mini(relic_done, GameManager.RELICS_REQUIRED),
		GameManager.RELICS_REQUIRED]
	if boss_alive:
		quest += "｜亡靈將領仍在場上"
	# 進行中任務（iter-37）：QuestSystem 的 ACTIVE 任務附加在列尾。
	# HUD 每幀刷（本函式由 _process 驅動），任務事件不需要額外接線
	var active := _active_quests_text()
	if active != "":
		quest += "\n" + active
	quest_label.text = quest
	# 分批出場氛圍提示：場外還凍著備援波時，任務列下方淡字提醒
	# 「深處還有敵人」——放行那一刻計數減一，文字自動消失。
	# 「首批已生成」閘門在 _queued_enemies 內（未生成完回 0 → 顯示空字串）
	if wave_hint_label != null:
		var queued := _queued_enemies()
		wave_hint_label.text = "" if queued <= 0 else \
			("骷髏深處還有動靜…（%d）" % queued)


## 進行中任務清單（iter-37）："名稱 進度/目標（可交付）"逐行。
## QuestSystem 不在（舊測試局）回空字串——HUD 對任務系統零硬依賴
## 目前區域名標籤（iter-38）：WorldDirector.current_id → RegionDef.display_name
func _update_region_label() -> void:
	if region_label == null:
		return
	var wd := get_tree().get_first_node_in_group("world_director")
	if wd == null:
		region_label.text = ""
		return
	var rid: StringName = wd.get("current_id")
	var def: Resource = wd.call("def_of", rid)
	region_label.text = String(def.display_name) if def != null else ""
	# iter-41：區名後面接等級＋經驗（#13 HUD 可見）。ProgressSystem 是
	# autoload——--script 模式不在命名空間，經樹取（本檔同規慣例）
	var ps := get_tree().root.get_node_or_null("ProgressSystem")
	if ps != null:
		region_label.text += "　Lv%d　%s" % [
			int(ps.get("level")), String(ps.call("xp_display"))]
		var pts := int(ps.get("points"))
		if pts > 0:
			region_label.text += "　技能點 %d（7 攻擊 8 體力 9 精神）" % pts


func _active_quests_text() -> String:
	var qs := get_node_or_null("/root/QuestSystem")
	if qs == null:
		return ""
	var lines: Array = []
	for id in qs.defs:
		var stage: StringName = qs.call("get_stage", String(id))
		if stage != &"ACTIVE" and stage != &"COMPLETE":
			continue
		var q: Resource = qs.defs[id]
		var line := String(q.display_name)
		if int(q.goal_count) > 1 or String(q.goal_type) == "kill":
			line += " %d/%d" % [qs.call("get_progress", String(id)),
				int(q.goal_count)]
		if stage == &"COMPLETE":
			line += "（可交付）"
		lines.append(line)
	return "\n".join(PackedStringArray(lines))


## 場外佇列（未出場）敵數。只認目前場景、且「首批已生成完毕」的
## SpawnSystem：生成有 2 幀閘門＋defer，生成前 _backlog 恆空（會閃
## 「（0）」）；且 register 與 _backlog.append 分屬連續幀，半生成中途
## 抓拍的兩個計數不一致（iter-22 實測截到「剩 6＋佇列（1）」的過渡幀）。
## 選單背景自帶的 World/SpawnSystem 實例不算（其怪在選單局生成）
func _queued_enemies() -> int:
	var sc := get_tree().current_scene
	if sc == null:
		return 0
	var ss := sc.get_node_or_null("SpawnSystem")
	if ss == null:
		return 0
	var spawned_v: Variant = ss.get("_spawned")
	if spawned_v == null or not bool(spawned_v):
		return 0
	var n := 0
	var backlog: Variant = ss.get("_backlog")
	if backlog is Array:
		for holder in backlog:
			if holder != null and is_instance_valid(holder) and holder.get_child_count() > 0:
				n += 1
	return n


func _show_result(won: bool) -> void:
	# 結算畫面凍結戰局：暫停場景樹（AI 停止追殺屍體、在途火球凍結），
	# UI 靠 HUD/PauseMenu 的 WHEN_PAUSED 繼續運作。R 重開路徑
	# （Main._unhandled_input）與結算按鈕都會先解除暫停，不會卡死。
	if not won:
		get_tree().paused = true
	result_panel.visible = true
	result_label.text = "勝利" if won else "你死了"
	result_label.add_theme_color_override("font_color", Color(0.9, 0.75, 0.3) if won else Color(0.8, 0.25, 0.2))
	if _fonts != null:
		result_label.add_theme_font_override("font", _fonts)
		# 不用 $ 路徑：--script 模式手動 add_child 的場景 unique_name_in_owner
		# 未解析，$ 節點引用為 null（實測噴 get_children on null）
		var rbtns2 := result_panel.get_node_or_null("Buttons")
		if rbtns2 != null:
			for b in rbtns2.get_children():
				(b as Button).add_theme_font_override("font", _fonts)
	new_record_label.text = ""
	if won:
		# iter-35：擊殺數用全圖 slain 口徑（場上死亡＋區外），與 SaveSystem
		# 同步；total−alive 在多區帳下會把未探明區外怪算成已殺
		var kills := int(GameManager.call("_slain_total"))
		_best_key = "best_%d_%d" % [GameManager.monsters_total, GameManager.RELICS_REQUIRED]
		var best: int = int(ConfigStore.get_value(_best_key, 99999))
		if kills < best:
			ConfigStore.set_value(_best_key, kills)
			new_record_label.text = "新紀錄：用 %d 次擊殺完成！" % kills
		else:
			new_record_label.text = "本次擊殺 %d（紀錄 %d）" % [kills, best]
	_show_countdown()


## 結算倒數提示＋自動回選單：勝（game_won）敗（game_lost）都由 GameManager
## 設 DEFEAT_MENU_DELAY 倒數（_process ALWAYS 活著跑完結算暫停）。
var _menu_countdown := -1.0


func _show_countdown() -> void:
	_menu_countdown = Constants.DEFEAT_MENU_DELAY
	_countdown_last_usec = Time.get_ticks_usec()
	countdown_label.text = ""


func _on_retry() -> void:
	GameManager.set_paused(false)
	get_tree().paused = false
	# 同 _on_menu：死亡場景重開前釋放玩家（含屍體），reload 會重建。
	# 迴避 4.8 remove_from_group 群組改名 bug 造成的跨場景殘留。
	var pl := get_tree().get_first_node_in_group("player")
	if pl != null and is_instance_valid(pl):
		pl.free()
	get_tree().reload_current_scene()


func _on_menu() -> void:
	GameManager.set_paused(false)
	GameManager.state = GameManager.AppState.MENU
	get_tree().paused = false
	# 玩家節點必須在換場前釋放：Godot 4.8 雷——remove_from_group 對
	# 「群組名等於自身 StringName 屬性值」的節點（faction=&"player"）會
	# 把群組改名而非移除，屍體跨場景殘留被主選單背景戰役怪物攻擊。
	# 手動選單按鈕走這條路時玩家通常還活著，同樣要清。
	var pl := get_tree().get_first_node_in_group("player")
	if pl != null and is_instance_valid(pl):
		pl.free()
	get_tree().change_scene_to_file("res://scenes/ui/MainMenu.tscn")


## 戰敗倒數結束自動回主選單（結算畫面不用滑鼠也能離開）。
## 手動點按鈕會先把 state 切離 LOST，倒數不會二次觸發。
func _on_defeat_timeout() -> void:
	# 玩家節點（屍體）由 _on_menu 統一釋放（4.8 remove_from_group 群組
	# 改名 bug：只能釋放物件讓群組歸屬隨之消失），這裡直接換場。
	_on_menu()
