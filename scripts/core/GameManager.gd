extends Node
## 全局遊戲狀態中樞（訊號向上、呼叫向下）
## process_mode=ALWAYS：LOST 結算會暫停場景樹，遊戲層倒數（回主選單）
## 必須在暫停中繼續走

signal player_hp_changed(hp: float, max_hp: float)
signal player_mana_changed(mana: float, max_mana: float)
signal player_died
signal monster_count_changed(alive: int, total: int)
signal item_collected(item_name: String, count: int)
signal quest_completed(quest_id: StringName)
signal game_won
signal game_lost
## 戰敗結算倒數結束（遊戲層計時，綁 autoload 進主場景樹，暫停後照走）
signal defeat_timeout

enum AppState { BOOT, MENU, PLAYING, PAUSED, WON, LOST }

var state: int = AppState.BOOT
var monsters_alive := 0
var monsters_total := 0
var relics_collected := 0
var _defeat_timer := 0.0
const RELICS_REQUIRED := 3


func _ready() -> void:
	# LOST 結算會暫停場景樹（AI 停止追殺屍體）；遊戲層倒數必須照走
	process_mode = Node.PROCESS_MODE_ALWAYS


func start_game() -> void:
	state = AppState.PLAYING
	monsters_alive = 0
	monsters_total = 0
	relics_collected = 0
	_defeat_timer = 0.0


## 掐掉結算倒數但保留 state（換場路徑自己會切 state；這裡是給
## 讀檔邊界防呆用：apply_loaded_progress 可能同步判出 WON 設了倒數，
## 玩家剛讀檔就被結算面板蓋臉）。state 留在 WON 沒有副作用：
## _process 只在 _defeat_timer≥0 才倒數，_check_victory 也只在 PLAYING 跑
func cancel_countdown() -> void:
	_defeat_timer = 0.0


## 清除上一局殘留的怪物與遺物（重開場景前呼叫）。
## 只清怪物群組：絕不能用 call_group 或把 "queue_free" 當字串方法名傳給
## CharacterBody3D——Godot 4 的字串 method 呼叫會解析到 Object.free()（同步釋放），
## 直接刪掉整個角色子樹（實測會連 Player 一起消失）。
func clear_world_entities() -> void:
	for m in get_tree().get_nodes_in_group("hostile_monster"):
		if is_instance_valid(m):
			m.queue_free()
	for r in get_tree().get_nodes_in_group("relic"):
		if is_instance_valid(r):
			r.queue_free()


## 讀檔對帳：灌入累計擊殺/聖物數。relics_collected 必須回填——HUD 任務列
## 直接讀這個計數，不回填的話讀檔後任務列永遠顯示 0/3。
## 聖物的「場上清點」由 relic 群組負責（勝利判定），與此計數互不重複。
## ★ 呼叫時機（iter-16 踩坑收斂）：必須在 SpawnSystem.spawn_all() 回填
## 完成「之後」。spawn_all 的語意是「本局 register 從零累加＋存檔 killed
## ＝ 總數」；本函式用存檔 total 直接覆蓋為權威值，順序反了會被回填沖掉
func apply_loaded_progress(total: int, killed: int, relics: int) -> void:
	monsters_total = maxi(0, total)
	monsters_alive = maxi(0, monsters_total - maxi(0, killed))
	relics_collected = maxi(0, relics)
	monster_count_changed.emit(monsters_alive, monsters_total)


func register_monster(m: Node) -> void:
	monsters_total += 1
	monsters_alive += 1
	monster_count_changed.emit(monsters_alive, monsters_total)


func on_monster_died(_m: Node) -> void:
	monsters_alive -= 1
	monster_count_changed.emit(monsters_alive, monsters_total)
	_check_victory()


func on_relic_collected(_item_name: String) -> void:
	# 保留 item_collected 訊號給 HUD/任務；聖物勝利門檻以 relics 群組清點為準
	relics_collected += 1
	item_collected.emit(_item_name, relics_collected)
	_check_victory()


func _check_victory() -> void:
	if state != AppState.PLAYING:
		return
	var relics_left := get_tree().get_nodes_in_group("relic").size()
	if monsters_alive <= 0 and monsters_total > 0 and relics_left <= 0:
		# 經 GameManager 統一入口：設結算倒數後才發 game_won
		on_player_won()


func on_player_died() -> void:
	if state == AppState.PLAYING:
		state = AppState.LOST
		_defeat_timer = Constants.DEFEAT_MENU_DELAY
		_defeat_last_usec = Time.get_ticks_usec()
		player_died.emit()
		game_lost.emit()


## 勝利也走同款倒數：結算不用滑鼠也能自動回主選單（勝敗對稱）。
## 訊號沿用 defeat_timeout（語意＝「結算倒數結束回選單」），
## HUD._on_defeat_timeout 統一處理換場。
func on_player_won() -> void:
	if state == AppState.PLAYING:
		state = AppState.WON
		_defeat_timer = Constants.DEFEAT_MENU_DELAY
		_defeat_last_usec = Time.get_ticks_usec()
		game_won.emit()


## 給讀檔路徑補跑勝利檢查（private 的 _check_victory 只在 PLAYING 跑，
## 详见 Main.gd 讀檔段：邊界存檔重建後條件成立但没人觸發檢查）
func check_victory_now() -> void:
	_check_victory()


## 結算倒數回主選單（掛 autoload 的 _process：process_mode=ALWAYS，
## 結算暫停場景樹時倒數照走；計時器綁場景節點會在換場時靜默消失）
## 用真實秒（ticks_usec）而不是 delta：結算瞬間常撞上致命一擊的頓幀
## （Engine.time_scale 壓到 0.2），delta 計時會把 4 秒倒數拖成 20 秒。
var _defeat_last_usec := 0


func _process(_delta: float) -> void:
	# 結算/換場（_on_retry / _on_menu / _on_defeat_timeout）第一步都把 state
	# 切離結算態，這裡同步取消待觸發的倒數——否則 4 秒計時器會在玩家已經
	# 「重新開始」或「回到選單」後再發作，把新戰役踢回主選單
	if state != AppState.LOST and state != AppState.WON:
		_defeat_timer = 0.0
		return
	if _defeat_timer < 0.0:
		return
	var now_usec := Time.get_ticks_usec()
	var real := float(now_usec - _defeat_last_usec) / 1_000_000.0
	_defeat_last_usec = now_usec
	# 时钟跳動（系統時間被改）不出現負扣；單幀最多扣 1 秒
	_defeat_timer -= clampf(real, 0.0, 1.0)
	if _defeat_timer <= 0.0:
		_defeat_timer = -1.0
		defeat_timeout.emit()


func set_paused(paused: bool) -> void:
	if state != AppState.PLAYING and state != AppState.PAUSED:
		return
	state = AppState.PAUSED if paused else AppState.PLAYING
	get_tree().paused = paused
